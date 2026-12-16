open Cfr_solver
open Cmdliner
module F = Figgie
module B = Figgie_bots

let parse_lineup s =
  let names = String.split_on_char ',' s |> List.map String.trim in
  let bots = List.filter_map B.find names in
  if List.length bots <> List.length names then
    Error
      (`Msg
         (Printf.sprintf "unknown bot in %S; known: %s" s
            (String.concat ", " (List.map (fun (b : F.bot) -> b.name) B.all))))
  else if List.length bots < 4 || List.length bots > 5 then
    Error (`Msg "figgie takes 4 or 5 players")
  else Ok (Array.of_list bots)

let tournament lineup games ticks seed =
  Result.map
    (fun bots ->
      let start = Unix.gettimeofday () in
      let r = B.tournament (Rng.make seed) ~games ~ticks bots in
      Format.printf "%d games of %d ticks, seats shuffled, %.2fs@." games ticks
        (Unix.gettimeofday () -. start);
      Format.printf "%-16s %10s %8s@." "bot" "mean pnl" "stderr";
      Array.iteri
        (fun i (s : B.stats) ->
          Format.printf "%-16s %+10.2f %8.2f@." bots.(i).F.name s.mean s.stderr)
        r)
    (parse_lineup lineup)

let parse_hand s =
  let h = Array.make 4 0 in
  let rec go i =
    if i >= String.length s then Ok h
    else
      match
        Array.find_index
          (fun x -> F.letter x = Char.uppercase_ascii s.[i])
          F.suits
      with
      | None -> Error (`Msg (Printf.sprintf "bad suit %c in %S" s.[i] s))
      | Some k ->
          let j = ref (i + 1) in
          while !j < String.length s && s.[!j] >= '0' && s.[!j] <= '9' do
            incr j
          done;
          if !j = i + 1 then
            Error (`Msg (Printf.sprintf "no count after %c" s.[i]))
          else begin
            h.(k) <- h.(k) + int_of_string (String.sub s (i + 1) (!j - i - 1));
            go !j
          end
  in
  go 0

let hand s players =
  Result.bind (parse_hand s) (fun h ->
      let size = Array.fold_left ( + ) 0 h in
      if players < 4 || players > 5 then
        Error (`Msg "figgie takes 4 or 5 players")
      else if size <> 40 / players then
        Error
          (`Msg
             (Printf.sprintf "a %d-player hand has %d cards" players
                (40 / players)))
      else if Array.exists (fun x -> x > 12) h then
        Error (`Msg "at most 12 of a suit")
      else
        let post = F.posterior h in
        let g = F.goal_probs post in
        let others = Array.make (players - 1) (40 / players) in
        Format.printf "expected payout %.2f (ante %d)@.@."
          (F.expected_payout post h others)
          (F.ante players);
        Format.printf "%-6s %6s %6s %8s %8s@." "suit" "held" "goal" "buy" "sell";
        Array.iteri
          (fun i s ->
            Format.printf "%-6s %6d %6.3f %8.2f %8s@."
              (String.make 1 (F.letter s))
              h.(i) g.(i)
              (F.buy_value post h others s)
              (if h.(i) > 0 then
                 Printf.sprintf "%.2f" (F.sell_value post h others s)
               else "-"))
          F.suits;
        Ok ())

let mean_stderr xs =
  let n = float_of_int (Array.length xs) in
  let m = Array.fold_left ( +. ) 0. xs /. n in
  let v =
    Array.fold_left (fun a x -> a +. ((x -. m) ** 2.)) 0. xs /. (n -. 1.)
  in
  (m, sqrt (v /. n))

let uniform _ n = Array.make n (1. /. float_of_int n)

let local_best_response rules cfg games seed profiles =
  Format.printf
    "@.local best response at seat 0 (%d samples of %d proposals, %s \
     continuation), %d games@."
    cfg.Figgie_lbr.samples cfg.proposals
    (match cfg.continuation with Passive -> "passive" | Profile -> "profile")
    games;
  Format.printf "%-10s %16s %16s %16s %6s %6s %6s %8s@." "profile" "itself"
    "lbr" "gain" "pass" "quote" "take" "seconds";
  List.iter
    (fun (name, policy) ->
      let start = Unix.gettimeofday () in
      let r = Figgie_lbr.evaluate cfg rules policy ~games ~seed in
      let m0, s0 = mean_stderr r.base
      and m1, s1 = mean_stderr r.lbr
      and g, sg = mean_stderr (Array.map2 ( -. ) r.lbr r.base) in
      let st = r.stats in
      let pct n = 100. *. float_of_int n /. float_of_int (max 1 st.decisions) in
      Format.printf
        "%-10s %+9.2f +- %4.2f %+9.2f +- %4.2f %+9.2f +- %4.2f %5.1f%% %5.1f%% \
         %5.1f%% %8.1f@."
        name m0 s0 m1 s1 g sg (pct st.passes) (pct st.quotes) (pct st.takes)
        (Unix.gettimeofday () -. start);
      if st.blind > 0 then
        Format.printf
          "  %d of %d decisions had no proposal the profile could explain@."
          st.blind st.decisions)
    profiles

let solve_figgie players pace rounds abstraction field sampling iterations br
    playouts games ticks seed top lbr samples proposals continuation =
  if players < 4 || players > 5 then Error (`Msg "figgie takes 4 or 5 players")
  else if rounds < 1 then Error (`Msg "rounds must be positive")
  else
    let rules = Figgie_abs.{ players; rounds; pace; abstraction } in
    let bots =
      [| B.fundamentalist (); B.counter (); B.bottom_feeder; B.noise |]
    in
    let fill =
      Array.init (players - 1) (fun i -> bots.(i mod Array.length bots))
    in
    let (module A : Lazy_mccfr.GAME) =
      if field then
        (module Figgie_abs.Against (struct
          let rules = rules
          let field = fill
        end))
      else
        (module Figgie_abs.Make (struct
          let rules = rules
        end))
    in
    let module Z = Lazy_mccfr.Make (A) in
    let fixed p = if field && p > 0 then Some uniform else None in
    let z = Z.create ~seed ~fixed ~sampling () in
    let start = Unix.gettimeofday () in
    Format.printf "%s: external-sampling MCCFR%s, %d iterations@.@." A.name
      (match sampling with
      | Every -> ""
      | Average _ -> " with average strategy sampling")
      iterations;
    Format.printf "%10s %9s %12s %9s@." "iteration" "infosets" "nodes" "seconds";
    List.iter
      (fun k ->
        Z.run z (k - Z.iterations z);
        Format.printf "%10d %9d %12d %9.1f@." k (Z.infosets z) (Z.touched z)
          (Unix.gettimeofday () -. start))
      (Report.checkpoints iterations);
    let blueprint = Z.average z in
    let score learner others k =
      (Z.playout
         (Rng.make ((1_000_000 * seed) + k))
         (fun p -> if p = 0 then learner else others)).(0)
    in
    if not field then begin
      Format.printf
        "@.seat 0 against %d copies of a fixed profile, %d paired deals@."
        (players - 1) playouts;
      Format.printf "%-10s %16s %16s %16s@." "profile" "itself" "best response"
        "gain";
      List.iter
        (fun (name, others) ->
          let r =
            Z.create ~seed:(seed + 1)
              ~fixed:(fun p -> if p = 0 then None else Some others)
              ()
          in
          Z.run r br;
          let u0 = Array.init playouts (score others others)
          and u1 = Array.init playouts (score (Z.average r) others) in
          let m0, s0 = mean_stderr u0
          and m1, s1 = mean_stderr u1
          and g, sg = mean_stderr (Array.map2 ( -. ) u1 u0) in
          Format.printf
            "%-10s %+9.2f +- %4.2f %+9.2f +- %4.2f %+9.2f +- %4.2f@." name m0 s0
            m1 s1 g sg)
        [ ("uniform", uniform); ("mccfr", blueprint) ];
      if lbr > 0 then
        local_best_response rules
          { Figgie_lbr.default with samples; proposals; continuation }
          lbr seed
          [ ("uniform", uniform); ("mccfr", blueprint) ]
    end;
    Format.printf "@.one seat in a field of %s, %d games of %d ticks@."
      (String.concat ", "
         (Array.to_list (Array.map (fun (b : F.bot) -> b.name) fill)))
      games ticks;
    Format.printf "%-16s %10s %8s@." "bot" "mean pnl" "stderr";
    List.iter
      (fun (b : F.bot) ->
        let r =
          B.tournament (Rng.make seed) ~games ~ticks (Array.append [| b |] fill)
        in
        Format.printf "%-16s %+10.2f %8.2f@." b.name r.(0).mean r.(0).stderr)
      [
        Figgie_abs.bot ~abs:abstraction ~name:"mccfr" ~pace ~rounds blueprint;
        Figgie_abs.bot ~abs:abstraction ~name:"abstract-uniform" ~pace ~rounds
          uniform;
        B.fundamentalist ();
        B.counter ();
        B.passive;
      ];
    let keys =
      Strategy.bindings (Z.average_strategy z)
      |> List.map (fun (key, e) -> (Z.mass z key, key, e))
      |> List.sort (fun (a, _, _) (b, _, _) -> compare b a)
      |> List.filteri (fun i _ -> i < top)
    in
    Format.printf
      "@.most visited infosets (round, confidence, held, bid, offer, \
       junk%s%s)@."
      (if abstraction.band > 0. then ", band" else "")
      (if abstraction.scoop then ", scoop" else "");
    List.iter
      (fun (_, key, (e : Strategy.entry)) ->
        Format.printf "%s  %s@." key
          (String.concat " "
             (Array.to_list
                (Array.mapi
                   (fun a l -> Printf.sprintf "%s %.2f" l e.probs.(a))
                   e.actions))))
      keys;
    Ok ()

let figgie_cmd =
  let lineup =
    Arg.(
      value
      & opt string "fundamentalist,counter,bottom-feeder,noise"
      & info [ "lineup" ] ~docv:"BOTS"
          ~doc:
            "Comma-separated bots, 4 or 5: passive, noise, \
             fundamentalist,              counter, bottom-feeder. \
             fundamentalist:E and counter:E quote E              dollars from \
             their value (default 2).")
  and games = Arg.(value & opt int 2000 & info [ "games" ] ~docv:"N")
  and ticks =
    Arg.(
      value & opt int 200
      & info [ "ticks" ] ~docv:"T"
          ~doc:"Each player acts once per tick, in a random order.")
  and seed = Arg.(value & opt int 1 & info [ "seed" ] ~docv:"S") in
  Cmd.v
    (Cmd.info "figgie"
       ~doc:"Play Figgie games between bots and report each bot's P&L.")
    Term.(term_result (const tournament $ lineup $ games $ ticks $ seed))

let hand_cmd =
  let h =
    Arg.(
      required
      & pos 0 (some string) None
      & info [] ~docv:"HAND" ~doc:"Counts per suit, e.g. S5C2H2D1.")
  and players = Arg.(value & opt int 4 & info [ "players" ] ~docv:"P") in
  Cmd.v
    (Cmd.info "figgie-hand"
       ~doc:
         "Exact posterior over the goal suit for a dealt hand, and what one \
          more or one less card of each suit is worth.")
    Term.(term_result (const hand $ h $ players))

let edge_sweep edges games ticks seed svg =
  let field = [ B.fundamentalist (); B.bottom_feeder; B.noise ] in
  Format.printf "%5s %18s %18s %18s %18s@." "edge" "counter" "fundamentalist"
    "bottom-feeder" "noise";
  let rows =
    List.init (edges + 1) (fun e ->
        let bots =
          Array.of_list (B.counter ~edge:(float_of_int e) () :: field)
        in
        let r = B.tournament (Rng.make seed) ~games ~ticks bots in
        Format.printf "%5d" e;
        Array.iter
          (fun (s : B.stats) ->
            Format.printf " %+10.2f +- %5.2f" s.mean s.stderr)
          r;
        Format.printf "@.";
        (float_of_int e, Array.map (fun (s : B.stats) -> s.mean) r))
  in
  Option.iter
    (fun f ->
      let curve i color name =
        {
          Plot.name;
          color;
          dash = false;
          xy = List.map (fun (e, m) -> (e, m.(i))) rows;
        }
      in
      Out_channel.with_open_text f (fun oc ->
          output_string oc
            (Plot.lines
               ~title:"Figgie: the counter's quote edge against a fixed field"
               ~xlabel:"counter's edge (dollars from its value)"
               ~ylabel:"mean profit per game (dollars)"
               ~note:
                 (Printf.sprintf "%d games per point, %d ticks, seats shuffled"
                    games ticks)
               [
                 curve 0 0 "counter";
                 curve 1 1 "fundamentalist";
                 curve 2 2 "bottom-feeder";
               ])))
    svg

let edge_cmd =
  let edges =
    Arg.(
      value & opt int 8
      & info [ "edges" ] ~docv:"E" ~doc:"Sweep edges 0 to $(docv).")
  and games = Arg.(value & opt int 2000 & info [ "games" ] ~docv:"N")
  and ticks = Arg.(value & opt int 200 & info [ "ticks" ] ~docv:"T")
  and seed = Arg.(value & opt int 1 & info [ "seed" ] ~docv:"S")
  and svg =
    Arg.(value & opt (some string) None & info [ "svg" ] ~docv:"FILE")
  in
  Cmd.v
    (Cmd.info "figgie-edge"
       ~doc:
         "How far from its value the card-counting bot should quote, against a \
          fundamentalist, a bottom-feeder and a noise trader.")
    Term.(const edge_sweep $ edges $ games $ ticks $ seed $ svg)

let abstraction_arg =
  Arg.(
    value
    & opt
        (enum
           (List.map
              (fun (a : Figgie_abs.abstraction) -> (a.name, a))
              Figgie_abs.abstractions))
        Figgie_abs.coarse
    & info [ "abs" ]
        ~doc:
          "Abstraction. $(b,coarse): four confidence buckets, quotes at fixed \
           fractions of value. $(b,fine): eight confidence buckets and a band \
           for the value of one more card. $(b,book): quotes one tick inside \
           the book or halfway to value. $(b,scoop): also buy other suits \
           offered below their value. $(b,full): fine, book and scoop.")

let solve_cmd =
  let opt_int names v doc = Arg.(value & opt int v & info names ~doc) in
  Cmd.v
    (Cmd.info "figgie-cfr"
       ~doc:
         "Train external-sampling MCCFR on abstracted Figgie, measure how much \
          a best response gains against it, and play it against the bots.")
    Term.(
      term_result
        (const solve_figgie
        $ opt_int [ "players" ] 4 "Players, 4 or 5."
        $ Arg.(
            value
            & opt
                (enum
                   [
                     ("events", Figgie_abs.Events); ("clock", Figgie_abs.Clock);
                   ])
                Figgie_abs.Events
            & info [ "pace" ]
                ~doc:
                  "$(b,clock): every player acts once per round. $(b,events): \
                   a round ends at the first trade or new best quote, a round \
                   where everyone passes ends the game, and after the last \
                   event everyone gets one closing turn to take quotes.")
        $ opt_int [ "rounds" ] 3
            "Rounds in the training game (events with $(b,--pace events))."
        $ abstraction_arg
        $ Arg.(
            value & flag
            & info [ "field" ]
                ~doc:
                  "Train seat 0 against the tournament field (the rule bots \
                   play the other seats) instead of in self-play.")
        $ Arg.(
            value
            & opt
                (enum
                   [
                     ("every", Lazy_mccfr.Every);
                     ( "average",
                       Lazy_mccfr.Average
                         { epsilon = 0.05; tau = 100.; beta = 100. } );
                   ])
                Lazy_mccfr.Every
            & info [ "sampling" ]
                ~doc:
                  "$(b,every): the traverser tries every action. $(b,average): \
                   average strategy sampling (Gibson et al. 2012) with epsilon \
                   0.05, tau 100 and beta 100.")
        $ opt_int [ "n"; "iterations" ] 2000 "MCCFR iterations."
        $ opt_int [ "br" ] 2000 "Iterations of the best-response learner."
        $ opt_int [ "playouts" ] 20000 "Playouts per best-response score."
        $ opt_int [ "games" ] 2000 "Games per tournament."
        $ opt_int [ "ticks" ] 3 "Ticks per tournament game."
        $ opt_int [ "seed" ] 1 "Seed."
        $ opt_int [ "top" ] 12 "Infosets to print."
        $ opt_int [ "lbr" ] 0
            "Games for a local best response (Lisy and Bowling 2017) with the \
             engine's full action set against each self-play profile; 0 skips \
             it."
        $ opt_int [ "samples" ] Figgie_lbr.default.samples
            "Worlds per local best response decision."
        $ opt_int [ "proposals" ] Figgie_lbr.default.proposals
            "Proposed deals per decision, resampled by how likely the profile \
             makes the other seats' moves."
        $ Arg.(
            value
            & opt
                (enum
                   [
                     ("passive", Figgie_lbr.Passive);
                     ("profile", Figgie_lbr.Profile);
                   ])
                Figgie_lbr.Passive
            & info [ "continuation" ]
                ~doc:
                  "What the local best response assumes it does after the \
                   current decision: $(b,passive) passes to the end, \
                   $(b,profile) plays the profile.")))

let cmds = [ figgie_cmd; hand_cmd; edge_cmd; solve_cmd ]
