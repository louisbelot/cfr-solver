open Cfr_solver
open Cmdliner
open Report

let decks =
  [ ("leduc", Leduc.standard); ("leduc5", { Leduc.ranks = 5; suits = 2 }) ]

type leaves = Full | Exact | Policy | Warm | Net

let leaves_name = function
  | Full -> "full"
  | Exact -> "exact"
  | Policy -> "policy"
  | Warm -> "warm"
  | Net -> "net"

let run (name, deck) leaves values queries budgets inner warm recycle floor
    samples steps hidden dagger seed csv svg =
  let variants =
    List.concat_map
      (fun l ->
        List.concat_map
          (fun v ->
            List.filter_map
              (fun q ->
                match (l, q) with
                | Full, (Lookahead.Mean | Solved) | Policy, Solved -> None
                | _ -> Some (l, v, q))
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
  let solution =
    lazy
      (let start = Unix.gettimeofday () in
       let train data = Solution_net.train ~hidden ~steps ~seed deck data in
       let random = Solution_net.generate ~seed ~iterations:inner deck samples
       and held =
         Solution_net.generate ~seed:(seed + 1) ~iterations:inner deck
           (max 1 (samples / 10))
       in
       let report round data net =
         Format.printf
           "  solution net round %d: %d situations, error train %.4f held-out \
            %.4f (stakes)  %.1f s@."
           round (Array.length data)
           (Solution_net.error net data)
           (Solution_net.error net held)
           (Unix.gettimeofday () -. start)
       in
       let rec grow round data net =
         report round data net;
         if round = dagger then net
         else
           let fresh =
             Solution_net.label ~iterations:inner deck
               (Rebel.solved_situations ~every:10 deck ~iterations:300
                  ~leaf:(fun () -> Solution_net.leaf net)
                  (fun () -> Solution_net.solver net))
           in
           let data = Array.append data fresh in
           grow (round + 1) data (train data)
       in
       grow 0 random (train random))
  in
  let rows = ref [] and curves = ref [] in
  List.iter
    (fun (l, v, query) ->
      let label =
        leaves_name l
        ^ (if l = Policy && floor > 0. then Printf.sprintf "/f%g" floor else "")
        ^ "/" ^ Deepstack.values_name v
        ^
        match query with
        | Lookahead.Current -> ""
        | Mean -> "/avg"
        | Solved when recycle > 1. -> Printf.sprintf "/solved/x%g" recycle
        | Solved when l = Net && dagger > 0 ->
            Printf.sprintf "/solved/d%d" dagger
        | Solved -> "/solved"
      in
      let leaf =
        match l with
        | Full -> None
        | Exact -> Some (fun () -> Lookahead.exact ~iterations:inner deck)
        | Policy ->
            Some (fun () -> Lookahead.on_policy ~floor ~iterations:inner deck)
        | Warm -> Some (Lookahead.warm ~iterations:warm deck)
        | Net when query = Solved ->
            let net = Lazy.force solution in
            Some (fun () -> Solution_net.leaf net)
        | Net ->
            let net = Lazy.force net in
            Some (fun () -> Value_net.leaf net)
      in
      let solver =
        match l with
        | Exact ->
            Some
              (Lookahead.recycled ~growth:recycle
                 (Lookahead.solver ~iterations:inner deck))
        | Warm ->
            Some
              (fun () ->
                Lookahead.recycled ~growth:recycle
                  (Lookahead.warm_solver ~iterations:warm deck ())
                  ())
        | Net when query = Solved ->
            let net = Lazy.force solution in
            Some (fun () -> Solution_net.solver net)
        | Full | Policy | Net -> None
      in
      let points =
        List.map
          (fun k ->
            let start = Unix.gettimeofday () in
            let r =
              Deepstack.both ~values:v ?leaf ?solver ~query deck ~iterations:k
            in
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

let rebel (name, deck) generations every iterations scores samples steps hidden
    seed csv svg =
  let clock = Unix.gettimeofday in
  let start = clock () in
  let label = Value_net.label ~iterations:200 deck in
  let train data = Value_net.train ~hidden ~steps ~seed deck data in
  let random = Value_net.generate ~seed ~iterations:200 deck samples in
  let held_random =
    Value_net.generate ~seed:(seed + 1) ~iterations:200 deck
      (max 1 (samples / 10))
  in
  let exact () = Lookahead.exact ~iterations:200 deck in
  let held_play =
    label
      (Rebel.situations ~every:(10 * every) deck ~iterations:(iterations / 3)
         exact)
  in
  Format.printf
    "%s: %d random situations, %d held-out random, %d held-out from play  %.0f \
     s@."
    name samples (Array.length held_random) (Array.length held_play)
    (clock () -. start);
  let rows = ref [] and curves = ref [] in
  let score tag data net =
    let er = Value_net.error net held_random
    and ep = Value_net.error net held_play in
    Format.printf "  %-10s %6d situations  error random %.4f  play %.4f@." tag
      (Array.length data) er ep;
    let points =
      List.map
        (fun k ->
          let t0 = clock () in
          let r =
            Deepstack.both
              ~leaf:(fun () -> Value_net.leaf net)
              deck ~iterations:k
          in
          let e = Deepstack.exploitability deck r.strategy in
          Format.printf "    resolving %5d  exploitability %s  %.1f s@." k
            (sci e)
            (clock () -. t0);
          rows :=
            Printf.sprintf "%s,%d,%.5f,%.5f,%d,%.8f" tag (Array.length data) er
              ep k e
            :: !rows;
          (k, e))
        scores
    in
    if List.length !curves < Plot.max_series then
      curves := { Plot.label = tag; dashed = tag = "random"; points } :: !curves
  in
  let oracle = label (Rebel.situations ~every deck ~iterations exact) in
  score "oracle" oracle (train oracle);
  let mixed = Array.append random oracle in
  score "mixed" mixed (train mixed);
  let net = ref (train random) and data = ref random in
  score "random" !data !net;
  for g = 1 to generations do
    let fresh =
      label
        (Rebel.situations ~every deck ~iterations (fun () ->
             Value_net.leaf !net))
    in
    data := Array.append !data fresh;
    net := train !data;
    score (Printf.sprintf "dagger %d" g) !data !net
  done;
  Option.iter
    (fun path ->
      write_file path
        (String.concat "\n"
           ("net,situations,error_random,error_play,iterations,exploitability"
          :: List.rev !rows)
        ^ "\n"))
    csv;
  Option.iter
    (fun path ->
      write_file path
        (Plot.loglog
           ~title:(Printf.sprintf "%s: where the value net is trained" name)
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
                        ("policy", Policy);
                        ("warm", Warm);
                        ("net", Net);
                      ]))
                [ Full; Exact; Net ]
            & info [ "leaves" ] ~docv:"LIST"
                ~doc:
                  "full (no depth limit), exact (solve the round-2 subgame at \
                   every leaf, best-response values), policy (the same solve, \
                   values of the solution itself), warm (one solver per leaf \
                   kept across calls, its average restarted each call) or net \
                   (trained value network).")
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
                (list
                   (enum
                      [
                        ("current", Lookahead.Current);
                        ("mean", Mean);
                        ("solved", Solved);
                      ]))
                [ Lookahead.Current ]
            & info [ "query" ] ~docv:"LIST"
                ~doc:
                  "Ranges the leaves are asked about: current (CFR-D) or mean \
                   (CFR-AVG, Brown et al. 2020: the average reach, with the \
                   answer differenced back to the current iterate) or solved \
                   (CFR-AVG as their Theorem 5 states it: solve at the average \
                   reach, evaluate that solution at the current reach; with \
                   net leaves a solution net predicts the solved subgame's \
                   payoff matrix instead).")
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
            value & opt float 1.
            & info [ "recycle" ] ~docv:"G"
                ~doc:
                  "With solved queries, re-solve a leaf only when its call \
                   count reaches the next term of a geometric schedule with \
                   ratio $(docv), and reuse the last solution in between. 1 \
                   re-solves on every call.")
        $ Arg.(
            value & opt float 0.
            & info [ "floor" ] ~docv:"F"
                ~doc:
                  "Policy leaves solve at each range plus $(docv) times its \
                   mean entry, so hands the current iterate never plays still \
                   get a reach.")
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
        $ Arg.(
            value & opt int 0
            & info [ "dagger" ] ~docv:"N"
                ~doc:
                  "Rounds of retraining the solution net on the queries that \
                   solved resolving with it makes (every 10th, at 300 \
                   iterations per solve).")
        $ Arg.(value & opt int 1 & info [ "seed" ] ~docv:"N" ~doc:"Seed.")
        $ Arg.(
            value
            & opt (some string) None
            & info [ "csv" ] ~docv:"FILE" ~doc:"Write the points as CSV.")
        $ Arg.(
            value
            & opt (some string) None
            & info [ "svg" ] ~docv:"FILE" ~doc:"Write a log-log chart."));
    Cmd.v
      (Cmd.info "rebel"
         ~doc:
           "Value nets trained where search asks (ReBeL, Brown et al. 2020): \
            collect the leaf queries of depth-limited resolving with the \
            current net, label them with exact round-2 solves, add them to the \
            data and retrain (DAgger). Compared with DeepStack's random \
            situations and with queries from exact-leaf resolving.")
      Term.(
        const rebel
        $ Arg.(
            value
            & opt (enum_of decks) ("leduc", Leduc.standard)
            & info [ "g"; "game" ] ~docv:"GAME" ~doc:"leduc or leduc5.")
        $ Arg.(
            value & opt int 3
            & info [ "generations" ] ~docv:"N" ~doc:"Retraining rounds.")
        $ Arg.(
            value & opt positive 10
            & info [ "every" ] ~docv:"N" ~doc:"Keep every N-th leaf query.")
        $ Arg.(
            value & opt positive 300
            & info [ "iterations" ] ~docv:"N"
                ~doc:"CFR+ iterations per solve while collecting.")
        $ Arg.(
            value
            & opt (list positive) [ 100; 300; 1000 ]
            & info [ "score" ] ~docv:"LIST"
                ~doc:"Iterations per solve for the exploitability check.")
        $ Arg.(
            value & opt positive 20000
            & info [ "samples" ] ~docv:"N" ~doc:"Random situations.")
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
