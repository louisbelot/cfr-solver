open Cfr_solver
open Report
open Cmdliner

let board =
  let parse s =
    match Scanf.sscanf_opt s "%dx%d-%d%!" (fun r c k -> (r, c, k)) with
    | Some (rows, cols, k) -> (
        match Phantom.grid ~rows ~cols ~k with
        | b -> Ok b
        | exception Invalid_argument m -> Error (`Msg m))
    | None -> Error (`Msg ("expected RxC-K, got " ^ s))
  in
  Arg.conv
    (parse, fun ppf (b : Phantom.board) -> Format.pp_print_string ppf b.name)

let samplings =
  [
    ("os", Phantom_mccfr.Outcome { epsilon = 0.6 });
    ("es", Phantom_mccfr.External);
  ]

let abstractions =
  List.map
    (fun a -> (Phantom.abstraction_name a, a))
    [ Phantom.Perfect; Fosf; Foi; Fos; Foe ]

let print_sizes (b : Phantom.board) chosen =
  let t0 = Unix.gettimeofday () in
  let s = Phantom.sizes b in
  Format.printf
    "%s: %d histories, %d terminal@.  infosets %d + %d = %d@.  infoset-action \
     pairs %d + %d = %d@.  (%.1f s)@."
    b.name s.histories s.terminals s.infosets.(0) s.infosets.(1)
    (s.infosets.(0) + s.infosets.(1))
    s.pairs.(0) s.pairs.(1)
    (s.pairs.(0) + s.pairs.(1))
    (Unix.gettimeofday () -. t0);
  List.iter
    (fun a ->
      if a <> Phantom.Perfect then
        let i, n = Phantom.abstract_sizes b a in
        Format.printf "  %-4s %d infosets, %d pairs@."
          (Phantom.abstraction_name a)
          i n)
    chosen

let uniform _ n = Array.make n (1. /. float_of_int n)

let versus b rng pi games =
  let total = ref 0. in
  for g = 1 to games do
    let seat = g land 1 in
    let u =
      Phantom.playout b rng
        (if seat = 0 then [| pi; uniform |] else [| uniform; pi |])
    in
    total := !total +. if seat = 0 then u else -.u
  done;
  !total /. float_of_int games

let run b abrupt sizes chosen kinds budgets per_decade exact games domains seed
    csv svg =
  let b = if abrupt then Phantom.abrupt b else b in
  print_sizes b kinds;
  if not sizes then begin
    let rows = ref [] and curves = ref [] in
    let budget j = List.nth budgets (min j (List.length budgets - 1)) in
    List.iteri
      (fun j sampling ->
        List.iter
          (fun abstraction ->
            let name =
              Phantom_mccfr.sampling_name sampling
              ^
              if abstraction = Phantom.Perfect then ""
              else "/" ^ Phantom.abstraction_name abstraction
            in
            let t = Phantom_mccfr.create ~seed ~abstraction b sampling in
            let rng = Rng.make (seed + 1) in
            let clock = ref 0. and points = ref [] in
            Format.printf "@.%s@." name;
            List.iter
              (fun k ->
                let t0 = Unix.gettimeofday () in
                Phantom_mccfr.run t (k - Phantom_mccfr.iterations t);
                clock := !clock +. Unix.gettimeofday () -. t0;
                let pi = Phantom_mccfr.average t in
                let v = versus b rng pi games in
                let e =
                  if exact then begin
                    let t0 = Unix.gettimeofday () in
                    let e = Phantom.exploitability ~domains b pi in
                    Format.printf "    exploitability %.6f (%.1f s)@." e
                      (Unix.gettimeofday () -. t0);
                    points := (Phantom_mccfr.touched t, e) :: !points;
                    Some e
                  end
                  else None
                in
                Format.printf
                  "  %9d iterations  %11d nodes  %8d infosets  %7.1f s  vs \
                   uniform %+.4f@."
                  k (Phantom_mccfr.touched t) (Phantom_mccfr.infosets t) !clock
                  v;
                rows :=
                  Printf.sprintf "%s,%d,%d,%d,%.3f,%.6f,%s" name k
                    (Phantom_mccfr.touched t) (Phantom_mccfr.infosets t) !clock
                    v
                    (match e with
                    | Some e -> Printf.sprintf "%.8f" e
                    | None -> "")
                  :: !rows)
              (log_checkpoints per_decade (budget j));
            curves :=
              { Plot.label = name; dashed = false; points = List.rev !points }
              :: !curves)
          kinds)
      chosen;
    Option.iter
      (fun path ->
        write_file path
          (String.concat "\n"
             ("sampling,iterations,nodes,infosets,seconds,vs_uniform,exploitability"
            :: List.rev !rows)
          ^ "\n"))
      csv;
    match svg with
    | Some path when exact ->
        write_file path
          (Plot.loglog
             ~title:
               (Printf.sprintf "Phantom tic-tac-toe %s, exact exploitability"
                  b.name)
             ~xlabel:"nodes touched" ~ylabel:"exploitability" (List.rev !curves))
    | Some _ -> Format.eprintf "--svg needs --exact@."
    | None -> ()
  end

let cmds =
  [
    Cmd.v
      (Cmd.info "phantom"
         ~doc:
           "Phantom tic-tac-toe (by default the classical rules: a move into a \
            hidden enemy mark fails and the player tries again). Exact sizes \
            by a belief search, outcome- and external-sampling MCCFR on the \
            lazily expanded tree, and an exact best response.")
      Term.(
        const run
        $ Arg.(
            value & opt board Phantom.standard
            & info [ "board" ] ~docv:"RxC-K"
                ~doc:"Board rows, columns and line length.")
        $ Arg.(
            value & flag
            & info [ "abrupt" ]
                ~doc:"A failed move passes the turn (OpenSpiel's abrupt rules).")
        $ Arg.(value & flag & info [ "sizes" ] ~doc:"Print sizes and stop.")
        $ Arg.(
            value
            & opt (list (enum samplings)) [ List.assoc "os" samplings ]
            & info [ "sampling" ] ~docv:"LIST" ~doc:"os, es.")
        $ Arg.(
            value
            & opt (list (enum abstractions)) [ Phantom.Perfect ]
            & info [ "abstraction" ] ~docv:"LIST"
                ~doc:
                  "perfect, fosf, foi, fos, foe: the \
                   imperfect-recall                    abstractions of Lanctot \
                   et al. (2012).")
        $ Arg.(
            value
            & opt (list positive) [ 100_000 ]
            & info [ "n"; "iterations" ] ~docv:"LIST"
                ~doc:"Iterations, one per sampling scheme or one for all.")
        $ Arg.(
            value & opt positive 2
            & info [ "per-decade" ] ~docv:"K" ~doc:"Checkpoints per decade.")
        $ Arg.(
            value & flag
            & info [ "exact" ]
                ~doc:"Exact exploitability at every checkpoint (a full pass).")
        $ Arg.(
            value & opt positive 20_000
            & info [ "games" ] ~docv:"K"
                ~doc:"Sampled games against the uniform player per checkpoint.")
        $ Arg.(
            value
            & opt positive (Domain.recommended_domain_count ())
            & info [ "domains" ] ~docv:"D" ~doc:"Domains for the best response.")
        $ Arg.(value & opt int 1 & info [ "seed" ] ~docv:"S" ~doc:"Seed.")
        $ Arg.(
            value
            & opt (some string) None
            & info [ "csv" ] ~docv:"FILE" ~doc:"Write checkpoints to $(docv).")
        $ Arg.(
            value
            & opt (some string) None
            & info [ "svg" ] ~docv:"FILE" ~doc:"Plot exploitability to $(docv)."));
  ]
