open Cfr_solver
open Cmdliner

let parse s =
  let digits a = String.for_all (fun c -> c >= '0' && c <= '9') a && a <> "" in
  let num i = Char.code s.[i] - 48 in
  let n = String.length s in
  if n = 5 && String.sub s 0 2 = "2B" && digits (String.sub s 2 3) then
    Ok
      (Battleship.game
         {
           Battleship.baseline with
           height = num 2;
           width = num 3;
           shots = num 4;
         })
  else if
    n >= 3
    && s.[1] = 'K'
    && digits (String.sub s 0 1)
    && digits (String.sub s 2 (n - 2))
  then
    let players = num 0 and ranks = int_of_string (String.sub s 2 (n - 2)) in
    match Kuhn_n.game ~ranks players with
    | g -> Ok (module (val g) : Multi.S)
    | exception Invalid_argument m -> Error (`Msg m)
  else
    match String.split_on_char ':' s with
    | [ "sheriff"; i; r ] when digits i && digits r ->
        Ok
          (Sheriff.game
             {
               Sheriff.baseline with
               items = int_of_string i;
               rounds = int_of_string r;
             })
    | _ ->
        Error (`Msg ("expected 2Bhwr, nKr or sheriff:ITEMS:ROUNDS, got " ^ s))

let game =
  Arg.conv
    ( (fun s -> Result.map (fun g -> (s, g)) (parse s)),
      fun ppf (s, _) -> Format.pp_print_string ppf s )

let concepts =
  [ ("nfcce", Efce_lp.Nfcce); ("efcce", Efce_lp.Efcce); ("efce", Efce_lp.Efce) ]

let run (label, g) chosen player exact sizes =
  let tree = Multi_tree.build g in
  Format.printf "%s: %d players, %d infosets, information complexity %d@." label
    tree.players (Array.length tree.keys) (Corr_dag.complexity tree);
  let objective =
    match player with Some i -> Efce_lp.Player i | None -> Efce_lp.Welfare
  in
  List.iter
    (fun concept ->
      let name =
        String.uppercase_ascii
          (fst (List.find (fun (_, c) -> c = concept) concepts))
      in
      let t0 = Unix.gettimeofday () in
      let d = Corr_dag.build ~concept tree in
      let vars, flows, rows = Corr_dag.size ~objective d in
      Format.printf
        "  %-5s augmented nodes %d, beliefs %d, edges %d (mediator %d), LP %d \
         x %d (%d flow) %.1f s@."
        name (Corr_dag.augmented d) (Corr_dag.beliefs d) (Corr_dag.edges d)
        (Corr_dag.prescriptions d) rows vars flows
        (Unix.gettimeofday () -. t0);
      if not sizes then begin
        let t0 = Unix.gettimeofday () in
        match Corr_dag.solve ~exact ~objective d with
        | Some r ->
            Format.printf "        optimum (%s), welfare %.6f, %.1f s@."
              (String.concat ", "
                 (Array.to_list (Array.map (Printf.sprintf "%.6f") r.values)))
              (Array.fold_left ( +. ) 0. r.values)
              (Unix.gettimeofday () -. t0)
        | None -> Format.printf "        no optimum found@."
      end)
    chosen

let cmds =
  [
    Cmd.v
      (Cmd.info "dag"
         ~doc:
           "Optimal NFCCE, EFCCE or EFCE through the correlation DAG of Zhang, \
            Farina, Celli and Sandholm (2022): the mediator-augmented game, \
            its team belief DAG and one LP. Games: 2Bhwr (Battleship), nKr \
            (Kuhn) or sheriff:ITEMS:ROUNDS.")
      Term.(
        const run
        $ Arg.(required & pos 0 (some game) None & info [] ~docv:"GAME")
        $ Arg.(
            value
            & opt (list (enum concepts)) (List.map snd concepts)
            & info [ "c"; "concepts" ] ~docv:"LIST" ~doc:"nfcce, efcce, efce.")
        $ Arg.(
            value
            & opt (some int) None
            & info [ "player" ] ~docv:"I"
                ~doc:"Maximize this player's utility instead of welfare.")
        $ Arg.(
            value & flag
            & info [ "exact" ] ~doc:"Verify the basis in rationals.")
        $ Arg.(value & flag & info [ "sizes" ] ~doc:"Build only, do not solve."));
  ]
