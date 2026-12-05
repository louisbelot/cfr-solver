open Cfr_solver
open Cmdliner
open Report

let games : (string * (module Continual.GAME)) list =
  [
    ("kuhn", (module Kuhn));
    ("leduc", (module Leduc));
    ( "leduc5",
      (module struct
        include (val Leduc.game { Leduc.ranks = 5; suits = 2 })

        let public = Leduc.public
        let observation = Leduc.observation
      end) );
  ]

let solvers =
  Continual.
    [
      ("cfr+", Full Cfr.Plus);
      ("os", Sampled { sampling = Mccfr.outcome; baseline = None });
      ( "vr-os",
        Sampled { sampling = Mccfr.outcome; baseline = Some (Mccfr.Rate 0.5) }
      );
      ("pos", Public { baseline = None; epsilon = 1. });
      ("pos-learned", Public { baseline = Some (Mccfr.Rate 0.5); epsilon = 1. });
      ( "pos-predictive",
        Public { baseline = Some Mccfr.Predictive; epsilon = 1. } );
    ]

type variant = {
  label : string;
  solver : Continual.solver;
  gadget : Continual.gadget;
  values : Continual.values;
  keep : bool;
}

let variants names gadgets values keeps =
  let both = List.mem true keeps && List.mem false keeps in
  List.concat_map
    (fun (name, solver) ->
      let keeps =
        match solver with Continual.Full _ -> [ false ] | _ -> keeps
      in
      List.concat_map
        (fun gadget ->
          List.concat_map
            (fun v ->
              List.filter_map
                (fun keep ->
                  if gadget = Continual.Unsafe && v <> Continual.Best then None
                  else
                    let label =
                      name
                      ^ (if gadget = Continual.Unsafe then "/unsafe" else "")
                      ^ (if v = Continual.Best then ""
                         else "/" ^ Continual.values_name v)
                      ^ if keep && both then "/keep" else ""
                    in
                    Some { label; solver; gadget; values = v; keep })
                keeps)
            values)
        gadgets)
    names

let mean xs = List.fold_left ( +. ) 0. xs /. float_of_int (List.length xs)

let run (name, (module G : Continual.GAME)) (wname, weighting) names gadgets
    values keeps iterations cfr_iterations seeds csv svg =
  let module C = Continual.Make (G) in
  let module B = Best_response.Make (G) in
  let variants = variants names gadgets values keeps in
  if Option.is_some svg && List.length variants > Plot.max_series then
    invalid_arg
      (Printf.sprintf "continual: --svg plots at most %d variants"
         Plot.max_series);
  Format.printf "%s, sampled solvers with %s, %d seed(s)@." name wname seeds;
  let rows = ref [] and curves = ref [] in
  List.iter
    (fun v ->
      let budgets, seeds =
        match v.solver with
        | Continual.Full _ -> (cfr_iterations, 1)
        | _ -> (iterations, seeds)
      in
      let points =
        List.map
          (fun k ->
            let start = Unix.gettimeofday () in
            let runs =
              List.init seeds (fun seed ->
                  let play p =
                    C.play ~gadget:v.gadget ~values:v.values ~keep:v.keep
                      ~weighting ~seed v.solver ~iterations:k p
                  in
                  let a = play P0 and b = play P1 in
                  let solves = a.resolves + b.resolves + 2 in
                  ( B.exploitability (Strategy.union a.strategy b.strategy),
                    B.exploitability a.blueprint,
                    float_of_int (a.touched + b.touched) /. float_of_int solves,
                    a.resolves + b.resolves ))
            in
            let cr = mean (List.map (fun (e, _, _, _) -> e) runs)
            and bp = mean (List.map (fun (_, e, _, _) -> e) runs)
            and nodes = mean (List.map (fun (_, _, n, _) -> n) runs)
            and resolves = List.hd runs |> fun (_, _, _, r) -> r in
            let secs = Unix.gettimeofday () -. start in
            Format.printf
              "  %-28s %7d  nodes/solve %.3e  resolves %d  cr %s  blueprint \
               %s  %.1f s@."
              v.label k nodes resolves (sci cr) (sci bp) secs;
            rows :=
              Printf.sprintf "%s,%d,%.0f,%d,%.8f,%.8f" v.label k nodes resolves
                cr bp
              :: !rows;
            (Float.to_int nodes, cr))
          budgets
      in
      curves :=
        {
          Plot.label = v.label;
          dashed = (match v.solver with Continual.Full _ -> true | _ -> false);
          points;
        }
        :: !curves)
    variants;
  Option.iter
    (fun path ->
      write_file path
        (String.concat "\n"
           ("variant,iterations,nodes_per_solve,resolves,exploitability,blueprint"
          :: List.rev !rows)
        ^ "\n"))
    csv;
  Option.iter
    (fun path ->
      write_file path
        (Plot.loglog
           ~title:(Printf.sprintf "%s: continual resolving, both seats" name)
           ~xlabel:"nodes touched per solve" ~ylabel:"exploitability"
           (List.rev !curves)))
    svg

let values =
  let parse s =
    match String.split_on_char ':' s with
    | [ "best" ] -> Ok Continual.Best
    | [ "average" ] -> Ok Continual.Average
    | [ "mixed"; t ] -> (
        match float_of_string_opt t with
        | Some t when t >= 0. -> Ok (Continual.Mixed t)
        | _ -> Error (`Msg ("bad threshold " ^ t)))
    | _ -> Error (`Msg ("unknown values " ^ s))
  in
  Arg.conv
    (parse, fun ppf v -> Format.pp_print_string ppf (Continual.values_name v))

let enum_of l = Arg.enum (List.map (fun (k, v) -> (k, (k, v))) l)

let cmds =
  [
    Cmd.v
      (Cmd.info "continual"
         ~doc:
           "Continual resolving (Moravcik et al. 2017, Sustr, Kovarik and Lisy \
            2019): solve the game once, then re-solve a gadget game at every \
            public state where the player acts, and measure the exploitability \
            of the strategy actually played from both seats.")
      Term.(
        const run
        $ Arg.(
            value
            & opt (enum_of games) ("leduc", List.assoc "leduc" games)
            & info [ "g"; "game" ] ~docv:"GAME" ~doc:"kuhn, leduc or leduc5.")
        $ Arg.(
            value
            & opt (enum_of Catalog.algorithms) ("cfr+", Cfr.Plus)
            & info [ "weighting" ] ~docv:"ALG"
                ~doc:"Regret and average updates of the sampled solvers.")
        $ Arg.(
            value
            & opt (list (enum_of solvers)) solvers
            & info [ "solvers" ] ~docv:"LIST"
                ~doc:
                  "cfr+, os, vr-os, pos, pos-learned or pos-predictive, \
                   comma-separated.")
        $ Arg.(
            value
            & opt
                (list (enum [ ("safe", Continual.Safe); ("unsafe", Unsafe) ]))
                [ Continual.Safe ]
            & info [ "gadget" ] ~docv:"LIST"
                ~doc:
                  "safe (the opponent may take its alternative value at every \
                   infoset) or unsafe (both ranges from the last solve).")
        $ Arg.(
            value
            & opt (list values) [ Continual.Best ]
            & info [ "values" ] ~docv:"LIST"
                ~doc:
                  "Opponent alternatives: best (best-response counterfactual \
                   values against the last solve), average (the values of its \
                   average profile) or mixed:T (best response where the \
                   opponent's own reach is below T, average elsewhere).")
        $ Arg.(
            value
            & opt (list bool) [ false ]
            & info [ "keep" ] ~docv:"LIST"
                ~doc:
                  "Warm-start each sampled re-solve from the previous solver's \
                   regrets and averages (true, false or both).")
        $ Arg.(
            value
            & opt (list positive) [ 100; 1_000; 10_000 ]
            & info [ "iterations" ] ~docv:"LIST"
                ~doc:"Iterations per solve for the sampled solvers.")
        $ Arg.(
            value
            & opt (list positive) [ 10; 30; 100; 300; 1_000 ]
            & info [ "cfr-iterations" ] ~docv:"LIST"
                ~doc:"Iterations per solve for cfr+.")
        $ Arg.(
            value & opt positive 1
            & info [ "seeds" ] ~docv:"S" ~doc:"Seeds per sampled point.")
        $ Arg.(
            value
            & opt (some string) None
            & info [ "csv" ] ~docv:"FILE" ~doc:"Write the points to $(docv).")
        $ Arg.(
            value
            & opt (some string) None
            & info [ "svg" ] ~docv:"FILE"
                ~doc:"Plot exploitability against nodes per solve to $(docv)."));
  ]
