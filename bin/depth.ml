open Cfr_solver
open Cmdliner
open Report

let decks =
  [ ("leduc", Leduc.standard); ("leduc5", { Leduc.ranks = 5; suits = 2 }) ]

type leaves = Full | Exact | Warm | Net

let leaves_name = function
  | Full -> "full"
  | Exact -> "exact"
  | Warm -> "warm"
  | Net -> "net"

let run (name, deck) leaves values queries budgets inner warm samples steps
    hidden seed csv svg =
  let variants =
    List.concat_map
      (fun l ->
        List.concat_map
          (fun v ->
            List.filter_map
              (fun q ->
                if l = Full && q = Lookahead.Mean then None else Some (l, v, q))
              queries)
          values)
      leaves
  in
  if Option.is_some svg && List.length variants > Plot.max_series then
    invalid_arg
      (Printf.sprintf "deepstack: --svg plots at most %d variants"
         Plot.max_series);
  Format.printf "%s, continual resolving from both seats@." name;
  let net =
    lazy
      (let start = Unix.gettimeofday () in
       let data = Value_net.generate ~seed ~iterations:inner deck samples in
       let held =
         Value_net.generate ~seed:(seed + 1) ~iterations:inner deck
           (max 1 (samples / 10))
       in
       let net = Value_net.train ~hidden ~steps ~seed deck data in
       Format.printf
         "  value net %s: %d samples, %d steps, error train %.4f held-out %.4f \
          (stakes)  %.1f s@."
         (String.concat "x" (List.map string_of_int hidden))
         samples steps (Value_net.error net data) (Value_net.error net held)
         (Unix.gettimeofday () -. start);
       net)
  in
  let rows = ref [] and curves = ref [] in
  List.iter
    (fun (l, v, query) ->
      let label =
        leaves_name l ^ "/" ^ Deepstack.values_name v
        ^ if query = Lookahead.Mean then "/avg" else ""
      in
      let leaf =
        match l with
        | Full -> None
        | Exact -> Some (fun () -> Lookahead.exact ~iterations:inner deck)
        | Warm -> Some (Lookahead.warm ~iterations:warm deck)
        | Net ->
            let net = Lazy.force net in
            Some (fun () -> Value_net.leaf net)
      in
      let points =
        List.map
          (fun k ->
            let start = Unix.gettimeofday () in
            let r = Deepstack.both ~values:v ?leaf ~query deck ~iterations:k in
            let e = Deepstack.exploitability deck r.strategy in
            let secs = Unix.gettimeofday () -. start in
            Format.printf
              "  %-16s %6d  resolves %d  leaf calls %d  exploitability %s  \
               %.1f s@."
              label k r.resolves r.leaf_calls (sci e) secs;
            rows :=
              Printf.sprintf "%s,%d,%d,%d,%.8f,%.2f" label k r.resolves
                r.leaf_calls e secs
              :: !rows;
            (k, e))
          budgets
      in
      curves := { Plot.label; dashed = l = Full; points } :: !curves)
    variants;
  Option.iter
    (fun path ->
      write_file path
        (String.concat "\n"
           ("variant,iterations,resolves,leaf_calls,exploitability,seconds"
          :: List.rev !rows)
        ^ "\n"))
    csv;
  Option.iter
    (fun path ->
      write_file path
        (Plot.loglog
           ~title:(Printf.sprintf "%s: depth-limited continual resolving" name)
           ~xlabel:"CFR+ iterations per solve" ~ylabel:"exploitability"
           (List.rev !curves)))
    svg

let enum_of l = Arg.enum (List.map (fun (k, v) -> (k, (k, v))) l)

let cmds =
  [
    Cmd.v
      (Cmd.info "deepstack"
         ~doc:
           "DeepStack-style continual resolving on Leduc (Moravcik et al. \
            2017): vector CFR+ over the public tree, a safe gadget at every \
            re-solve, and round 1 cut at the board with a value function at \
            the leaves (an exact solve or a trained network).")
      Term.(
        const run
        $ Arg.(
            value
            & opt (enum_of decks) ("leduc", Leduc.standard)
            & info [ "g"; "game" ] ~docv:"GAME" ~doc:"leduc or leduc5.")
        $ Arg.(
            value
            & opt
                (list
                   (enum
                      [
                        ("full", Full);
                        ("exact", Exact);
                        ("warm", Warm);
                        ("net", Net);
                      ]))
                [ Full; Exact; Net ]
            & info [ "leaves" ] ~docv:"LIST"
                ~doc:
                  "full (no depth limit), exact (solve the round-2 subgame at \
                   every leaf), warm (one solver per leaf kept across calls, \
                   its average restarted each call) or net (trained value \
                   network).")
        $ Arg.(
            value
            & opt
                (list
                   (enum
                      [
                        ("iterates", Deepstack.Iterates);
                        ("best", Best);
                        ("average", Average);
                      ]))
                [ Deepstack.Iterates ]
            & info [ "values" ] ~docv:"LIST"
                ~doc:
                  "Opponent values handed to the next re-solve: iterates \
                   (counterfactual values averaged over iterations, as \
                   DeepStack), best (best response to the average) or average.")
        $ Arg.(
            value
            & opt
                (list (enum [ ("current", Lookahead.Current); ("mean", Mean) ]))
                [ Lookahead.Current ]
            & info [ "query" ] ~docv:"LIST"
                ~doc:
                  "Ranges the leaves are asked about: current (CFR-D) or mean \
                   (CFR-AVG, Brown et al. 2020: the average reach, with the \
                   answer differenced back to the current iterate).")
        $ Arg.(
            value
            & opt (list positive) [ 30; 100; 300; 1000 ]
            & info [ "iterations" ] ~docv:"LIST"
                ~doc:"CFR+ iterations per solve.")
        $ Arg.(
            value & opt positive 200
            & info [ "inner" ] ~docv:"N"
                ~doc:"CFR+ iterations of an exact leaf solve.")
        $ Arg.(
            value & opt positive 10
            & info [ "warm" ] ~docv:"N"
                ~doc:"CFR+ iterations per call of a warm leaf.")
        $ Arg.(
            value & opt positive 20000
            & info [ "samples" ] ~docv:"N"
                ~doc:"Training situations for the net.")
        $ Arg.(
            value & opt positive 20000
            & info [ "steps" ] ~docv:"N" ~doc:"Adam steps.")
        $ Arg.(
            value
            & opt (list positive) [ 128; 128; 128 ]
            & info [ "hidden" ] ~docv:"LIST" ~doc:"Hidden layer widths.")
        $ Arg.(value & opt int 1 & info [ "seed" ] ~docv:"N" ~doc:"Seed.")
        $ Arg.(
            value
            & opt (some string) None
            & info [ "csv" ] ~docv:"FILE" ~doc:"Write the points as CSV.")
        $ Arg.(
            value
            & opt (some string) None
            & info [ "svg" ] ~docv:"FILE" ~doc:"Write a log-log chart."));
  ]
