open Cfr_solver
open Cmdliner
open Report

let games : (string * (module Pos.GAME)) list =
  [
    ("kuhn", (module Kuhn));
    ("leduc", (module Leduc));
    ( "leduc5",
      (module struct
        include (val Leduc.game { Leduc.ranks = 5; suits = 2 })

        let public = Leduc.public
      end) );
    ( "liars-1d4",
      Liars_dice.observable { Liars_dice.dice = 1; faces = 4; wild = true } );
    ("liars", Liars_dice.observable Liars_dice.standard);
  ]

type variant = {
  label : string;
  sampler : [ `Pos of Mccfr.baseline option * bool * float | `Os of bool ];
}

let parse_variant s =
  let label, spec =
    match String.index_opt s '=' with
    | Some i ->
        (String.sub s 0 i, String.sub s (i + 1) (String.length s - i - 1))
    | None -> (s, s)
  in
  let parts = String.split_on_char '/' spec in
  let sweep = List.mem "sweep" parts in
  let on, parts =
    List.partition (fun p -> String.starts_with ~prefix:"on:" p) parts
  in
  let rate r =
    match float_of_string_opt r with
    | Some r when r > 0. && r <= 1. -> Ok r
    | _ -> Error (`Msg ("expected a number in (0, 1], got " ^ r))
  in
  let pos b =
    match on with
    | [] -> Ok { label; sampler = `Pos (b, sweep, 1.) }
    | [ e ] ->
        Result.map
          (fun e -> { label; sampler = `Pos (b, sweep, e) })
          (rate (String.sub e 3 (String.length e - 3)))
    | _ -> Error (`Msg ("two on: parts in " ^ s))
  in
  match List.filter (( <> ) "sweep") parts with
  | [ "plain" ] -> pos None
  | [ "predictive" ] -> pos (Some Mccfr.Predictive)
  | [ "mean" ] -> pos (Some Mccfr.Mean)
  | [ "learned" ] -> pos (Some (Mccfr.Rate 0.5))
  | [ l ] when String.starts_with ~prefix:"learned:" l ->
      Result.bind
        (rate (String.sub l 8 (String.length l - 8)))
        (fun r -> pos (Some (Mccfr.Rate r)))
  | [ "os" ] when (not sweep) && on = [] -> Ok { label; sampler = `Os false }
  | [ "vr-os" ] when (not sweep) && on = [] -> Ok { label; sampler = `Os true }
  | _ -> Error (`Msg ("unknown variant " ^ s))

let variant =
  Arg.conv (parse_variant, fun ppf v -> Format.pp_print_string ppf v.label)

type run = {
  run : int -> unit;
  touched : unit -> int;
  average : unit -> Strategy.t;
  current : unit -> Strategy.t;
  spread : int -> float;
  covered : unit -> int;
}

let solver (module G : Pos.GAME) weighting seed v =
  let module E = Eval.Make (G) in
  match v.sampler with
  | `Pos (baseline, sweep, epsilon) ->
      let module P = Pos.Make (G) in
      let t = P.create ~seed ~weighting ~epsilon ?baseline () in
      if sweep then P.sweep t;
      {
        run = P.run t;
        touched = (fun () -> P.touched t);
        average = (fun () -> P.average_strategy t);
        current = (fun () -> P.current_strategy t);
        spread =
          (fun k ->
            let exact = E.expected_value (P.current_strategy t) in
            let sq = ref 0. in
            for _ = 1 to k do
              let c = P.split t in
              P.traverse c;
              sq := !sq +. ((P.estimate c -. exact) ** 2.)
            done;
            !sq /. float_of_int k);
        covered = (fun () -> P.covered t);
      }
  | `Os vr ->
      let module M = Mccfr.Make (G) in
      let baseline = if vr then Some (Mccfr.Rate 0.5) else None in
      let t = M.create ~seed ~weighting ?baseline Mccfr.outcome in
      {
        run = M.run t;
        touched = (fun () -> M.touched t);
        average = (fun () -> M.average_strategy t);
        current = (fun () -> M.current_strategy t);
        spread = (fun _ -> nan);
        covered = (fun () -> 0);
      }

let mean xs = List.fold_left ( +. ) 0. xs /. float_of_int (List.length xs)

let run (name, (module G : Pos.GAME)) (wname, weighting) variants iterations
    os_scale seeds per_decade samples csv svg variance_svg =
  let module B = Best_response.Make (G) in
  let module P = Pos.Make (G) in
  let shape = P.create () in
  Format.printf "%s: %d histories in %d public states, %s, %d seed(s)@." name
    (P.histories shape) (P.states shape) wname seeds;
  let ks = log_checkpoints per_decade iterations in
  let rows = ref [] and curves = ref [] and spreads = ref [] in
  List.iter
    (fun v ->
      let runs =
        List.init seeds (fun s -> solver (module G) weighting (s + 1) v)
      in
      let scale = match v.sampler with `Os _ -> os_scale | `Pos _ -> 1 in
      let done_ = ref 0 and clock = ref 0. in
      let points =
        List.map
          (fun k ->
            let k = k * scale in
            let start = Sys.time () in
            List.iter (fun r -> r.run (k - !done_)) runs;
            clock := !clock +. (Sys.time () -. start);
            done_ := k;
            let e =
              mean (List.map (fun r -> B.exploitability (r.average ())) runs)
            and nodes =
              mean (List.map (fun r -> float_of_int (r.touched ())) runs)
            and var =
              if samples > 0 then
                mean (List.map (fun r -> r.spread samples) runs)
              else nan
            in
            let covered =
              match v.sampler with
              | `Pos _ ->
                  Printf.sprintf "  covered %d/%d"
                    (List.fold_left min max_int
                       (List.map (fun r -> r.covered ()) runs))
                    (P.states shape)
              | `Os _ -> ""
            in
            Format.printf
              "  %-16s %10d  nodes %.3e  exploitability %s%s%s  %.1f s@."
              v.label k nodes (sci e)
              (if Float.is_nan var then "" else "  root mse " ^ sci var)
              covered !clock;
            rows :=
              Printf.sprintf "%s,%d,%.0f,%.8f,%.8g" v.label k nodes e var
              :: !rows;
            (Float.to_int nodes, e, k, var))
          ks
      in
      curves :=
        {
          Plot.label = v.label;
          dashed = (match v.sampler with `Os _ -> true | `Pos _ -> false);
          points = List.map (fun (n, e, _, _) -> (n, e)) points;
        }
        :: !curves;
      match v.sampler with
      | `Pos _ when samples > 0 ->
          spreads :=
            {
              Plot.label = v.label;
              dashed = false;
              points = List.map (fun (_, _, k, var) -> (k, var)) points;
            }
            :: !spreads
      | _ -> ())
    variants;
  Option.iter
    (fun path ->
      write_file path
        (String.concat "\n"
           ("variant,iterations,nodes,exploitability,root_mse" :: List.rev !rows)
        ^ "\n"))
    csv;
  Option.iter
    (fun path ->
      write_file path
        (Plot.loglog
           ~title:
             (Printf.sprintf
                "%s, %s: public outcome sampling against outcome sampling" name
                wname)
           ~xlabel:"nodes touched" ~ylabel:"exploitability" (List.rev !curves)))
    svg;
  match variance_svg with
  | Some path when samples > 0 ->
      write_file path
        (Plot.loglog
           ~title:
             (Printf.sprintf "%s, %s: variance of the root value estimate" name
                wname)
           ~xlabel:"iterations" ~ylabel:"mean squared error" (List.rev !spreads))
  | Some _ -> Format.eprintf "--variance-svg needs --samples@."
  | None -> ()

let enum_of l = Arg.enum (List.map (fun (k, v) -> (k, (k, v))) l)

let cmds =
  [
    Cmd.v
      (Cmd.info "pos"
         ~doc:
           "Public outcome sampling (Davis, Schmid and Bowling 2020): sample \
            public successors, enumerate private states, with plain, learned \
            or predictive baselines.")
      Term.(
        const run
        $ Arg.(
            value
            & opt (enum_of games) ("leduc", List.assoc "leduc" games)
            & info [ "game" ] ~docv:"GAME"
                ~doc:"kuhn, leduc, leduc5, liars-1d4 or liars.")
        $ Arg.(
            value
            & opt (enum_of Catalog.algorithms) ("cfr+", Cfr.Plus)
            & info [ "weighting" ] ~docv:"ALG"
                ~doc:"Regret and average updates.")
        $ Arg.(
            value
            & opt (list variant)
                (List.filter_map
                   (fun s -> Result.to_option (parse_variant s))
                   [ "plain"; "learned"; "predictive" ])
            & info [ "variants" ] ~docv:"LIST"
                ~doc:
                  "Comma-separated: plain, learned or learned:R (history \
                   baselines, exponential average with rate R), mean, \
                   predictive, any of them with /sweep (one full CFR pass \
                   first) or /on:E (sample public successors by their \
                   reach-weighted probability, mixed with uniform at rate E; \
                   uniform otherwise), and os or vr-os (outcome sampling, for \
                   scale). NAME=SPEC sets the label.")
        $ Arg.(
            value & opt positive 100_000
            & info [ "iterations" ] ~docv:"N" ~doc:"Iterations per run.")
        $ Arg.(
            value & opt positive 4
            & info [ "os-scale" ] ~docv:"K"
                ~doc:
                  "os and vr-os run $(docv) times as many iterations, so \
                   the                    samplers cover a similar number of \
                   nodes.")
        $ Arg.(
            value & opt positive 1 & info [ "seeds" ] ~docv:"S" ~doc:"Seeds.")
        $ Arg.(
            value & opt positive 2
            & info [ "per-decade" ] ~docv:"K" ~doc:"Checkpoints per decade.")
        $ Arg.(
            value & opt int 0
            & info [ "samples" ] ~docv:"K"
                ~doc:
                  "At each checkpoint, the mean squared error of the root \
                   value estimate over $(docv) independent passes.")
        $ Arg.(
            value
            & opt (some string) None
            & info [ "csv" ] ~docv:"FILE" ~doc:"Write checkpoints to $(docv).")
        $ Arg.(
            value
            & opt (some string) None
            & info [ "svg" ] ~docv:"FILE" ~doc:"Plot exploitability to $(docv).")
        $ Arg.(
            value
            & opt (some string) None
            & info [ "variance-svg" ] ~docv:"FILE"
                ~doc:"Plot the root estimate's error to $(docv)."));
  ]
