open Cfr_solver

let close ?(eps = 1e-9) what a b =
  if Float.abs (a -. b) > eps then Alcotest.failf "%s: %.12g vs %.12g" what a b

let concepts = Efce_lp.[ Efce; Efcce; Nfcce ]
let total = Array.fold_left ( +. ) 0.

let solve ?objective concept tree =
  let d = Corr_dag.build ~concept tree in
  (Option.get (Corr_dag.solve ~exact:true ?objective d)).values

let signal : (module Multi.S) =
  let module G = struct
    type history = int list

    let name = "signal3"
    let players = 3
    let root = []

    let pay = function
      | [ y; x; s; t ] ->
          Array.init 3 (fun i ->
              float_of_int
                (((3 * t) + (5 * s) + (7 * x) + (11 * y) + (13 * i)
                 + (s * x * i))
                 mod 5
                - 2))
      | _ -> assert false

    let node h =
      let two f = [ ("0", f 0); ("1", f 1) ] in
      match List.rev h with
      | [] -> Multi.Chance [ (0.5, [ 0 ]); (0.5, [ 1 ]) ]
      | [ t ] ->
          Decision
            {
              player = 0;
              infoset = Printf.sprintf "t%d" t;
              actions = two (fun s -> s :: h);
            }
      | [ _; s ] ->
          Decision
            {
              player = 1;
              infoset = Printf.sprintf "s%d" s;
              actions = two (fun x -> x :: h);
            }
      | [ _; _; _ ] ->
          Decision
            { player = 2; infoset = "y"; actions = two (fun y -> y :: h) }
      | _ -> Terminal (pay h)
  end in
  (module G)

let assignments (tree : Multi_tree.t) infosets =
  List.fold_left
    (fun acc k ->
      List.concat_map
        (fun p ->
          List.init
            (tree.offset.(k + 1) - tree.offset.(k))
            (fun a -> (k, a) :: p))
        acc)
    [ [] ] infosets

let definition ?(objective = Efce_lp.Welfare) concept (tree : Multi_tree.t) =
  let n = tree.players and infos = Array.length tree.keys in
  let path = Array.make infos [] in
  let rec walk (node : Multi_tree.node) seqs =
    match node with
    | Leaf _ -> ()
    | Chance (_, ch) -> Array.iter (fun c -> walk c seqs) ch
    | Decision (k, ch) ->
        let p = tree.owner.(k) in
        path.(k) <- seqs.(p);
        Array.iteri
          (fun a c ->
            let s = Array.copy seqs in
            s.(p) <- (k, a) :: seqs.(p);
            walk c s)
          ch
  in
  walk tree.root (Array.make n []);
  let mine p =
    List.filter (fun k -> tree.owner.(k) = p) (List.init infos Fun.id)
  in
  let after k j = j = k || List.mem_assoc k path.(j) in
  let reaches c k = List.for_all (fun (k', a) -> c.(k') = a) path.(k) in
  let plans p =
    List.map
      (fun choice ->
        let c = Array.make infos 0 in
        List.iter (fun (k, a) -> c.(k) <- a) choice;
        c)
      (assignments tree (mine p))
  in
  let joint =
    List.fold_left
      (fun acc p ->
        List.concat_map
          (fun prof -> List.map (fun c -> prof @ [ c ]) (plans p))
          acc)
      [ [] ] (List.init n Fun.id)
    |> List.map Array.of_list |> Array.of_list
  in
  let play prof =
    let rec go : Multi_tree.node -> float array = function
      | Leaf u -> u
      | Decision (k, ch) -> go ch.(prof.(tree.owner.(k)).(k))
      | Chance (pr, ch) ->
          let out = Array.make n 0. in
          Array.iteri
            (fun i c ->
              Array.iteri
                (fun q x -> out.(q) <- out.(q) +. (pr.(i) *. x))
                (go c))
            ch;
          out
    in
    go tree.root
  in
  let u = Array.map play joint in
  let triggers p =
    match concept with
    | Efce_lp.Nfcce -> [ ((fun _ -> true), mine p) ]
    | Efcce ->
        List.map
          (fun k -> (Fun.flip reaches k, List.filter (after k) (mine p)))
          (mine p)
    | Efce ->
        List.concat_map
          (fun k ->
            List.init
              (tree.offset.(k + 1) - tree.offset.(k))
              (fun a ->
                ( (fun c -> reaches c k && c.(k) = a),
                  List.filter (after k) (mine p) )))
          (mine p)
  in
  let rows = ref [] in
  for p = 0 to n - 1 do
    List.iter
      (fun (trig, region) ->
        List.iter
          (fun cont ->
            let coeffs =
              List.filter_map
                (fun v ->
                  let prof = joint.(v) in
                  if not (trig prof.(p)) then None
                  else
                    let d = Array.copy prof in
                    d.(p) <- Array.copy prof.(p);
                    List.iter (fun (k, a) -> d.(p).(k) <- a) cont;
                    let loss = u.(v).(p) -. (play d).(p) in
                    if loss = 0. then None else Some (v, Rat.of_float loss))
                (List.init (Array.length joint) Fun.id)
            in
            rows := { Lp.coeffs; rel = Ge; rhs = Rat.zero } :: !rows)
          (assignments tree region))
      (triggers p)
  done;
  let weight w =
    match objective with Efce_lp.Welfare -> total w | Player i -> w.(i)
  in
  let goal =
    List.mapi (fun v w -> (v, Rat.of_float (weight w))) (Array.to_list u)
  in
  let sum = List.init (Array.length joint) (fun v -> (v, Rat.one)) in
  match
    Lp.maximize ~vars:(Array.length joint) goal
      ({ Lp.coeffs = sum; rel = Eq; rhs = Rat.one } :: !rows)
  with
  | Optimal { value; _ } -> Rat.to_float value
  | Infeasible | Unbounded -> Alcotest.fail "definition lp failed"

let triangle_free () =
  List.iter
    (fun (name, g) ->
      let tree = Multi_tree.build g in
      let plan = Efce_lp.plan tree in
      List.iter
        (fun concept ->
          let vsf = Option.get (Efce_lp.solve ~exact:true ~concept plan) in
          close name (total vsf.values) (total (solve concept tree)))
        concepts)
    [
      ( "battleship 3x1",
        Battleship.game
          { Battleship.baseline with height = 3; width = 1; shots = 2 } );
      ( "sheriff 3/1",
        Sheriff.game { Sheriff.baseline with items = 3; rounds = 1 } );
      ( "sheriff 1/2",
        Sheriff.game { Sheriff.baseline with items = 1; rounds = 2 } );
    ]

let published () =
  let tree =
    Multi_tree.build
      (Battleship.game
         { Battleship.baseline with height = 3; width = 1; shots = 2 })
  in
  close "efce 3x1" (-13. /. 18.) (total (solve Efce tree));
  let sheriff =
    Multi_tree.build
      (Sheriff.game { Sheriff.baseline with items = 3; rounds = 1 })
  in
  List.iter2
    (fun concept want -> close "sheriff" want (total (solve concept sheriff)))
    concepts
    [ 420. /. 79.; 95. /. 12.; 540. /. 53. ]

let chance_players () =
  let tree = Multi_tree.build signal in
  List.iter
    (fun concept ->
      List.iter
        (fun objective ->
          let dag = solve ~objective concept tree in
          let want = definition ~objective concept tree in
          let got =
            match objective with
            | Efce_lp.Welfare -> total dag
            | Player i -> dag.(i)
          in
          close "signal3" want got)
        Efce_lp.[ Welfare; Player 0; Player 1; Player 2 ])
    concepts

let nested () =
  let tree = Multi_tree.build signal in
  List.iter
    (fun objective ->
      match List.map (fun c -> total (solve ~objective c tree)) concepts with
      | [ e; c; n ] ->
          if e > c +. 1e-9 || c > n +. 1e-9 then
            Alcotest.failf "efce %g, efcce %g, nfcce %g not nested" e c n
      | _ -> assert false)
    Efce_lp.[ Welfare; Player 0; Player 1; Player 2 ]

let zero_sum () =
  let tree = Multi_tree.build (module (val Kuhn_n.game 2) : Multi.S) in
  List.iter
    (fun concept ->
      let v = solve ~objective:(Player 0) concept tree in
      close ~eps:1e-7 "kuhn value" (-1. /. 18.) v.(0))
    concepts

let complexity () =
  let k g = Corr_dag.complexity (Multi_tree.build g) in
  Alcotest.(check int) "3K4" 12 (k (module (val Kuhn_n.game 3) : Multi.S));
  Alcotest.(check int) "signal3" 5 (k signal)

let untimeable () =
  let module G = struct
    type history = string

    let name = "skew"
    let players = 2
    let root = ""

    let node = function
      | "" ->
          Multi.Decision
            { player = 0; infoset = "a"; actions = [ ("l", "l"); ("r", "r") ] }
      | "l" ->
          Decision
            {
              player = 0;
              infoset = "b";
              actions = [ ("x", "lx"); ("y", "ly") ];
            }
      | "r" | "lx" | "ly" ->
          Decision
            { player = 1; infoset = "c"; actions = [ ("u", "u"); ("d", "d") ] }
      | _ -> Terminal [| 0.; 0. |]
  end in
  match Corr_dag.build (Multi_tree.build (module G)) with
  | _ -> Alcotest.fail "built an untimeable game"
  | exception Invalid_argument _ -> ()

let tests =
  [
    Alcotest.test_case "triangle free" `Quick triangle_free;
    Alcotest.test_case "published" `Quick published;
    Alcotest.test_case "chance and players" `Quick chance_players;
    Alcotest.test_case "nested" `Quick nested;
    Alcotest.test_case "zero sum" `Quick zero_sum;
    Alcotest.test_case "complexity" `Quick complexity;
    Alcotest.test_case "untimeable" `Quick untimeable;
  ]
