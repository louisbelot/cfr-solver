module type GAME = sig
  include Pos.GAME

  val observation : Game.player -> history -> string
end

type solver =
  | Full of Cfr.algorithm
  | Sampled of { sampling : Mccfr.sampling; baseline : Mccfr.baseline option }
  | Public of { baseline : Mccfr.baseline option; epsilon : float }

type gadget = Safe | Unsafe
type values = Average | Best | Mixed of float

let gadget_name = function Safe -> "safe" | Unsafe -> "unsafe"

let values_name = function
  | Average -> "average"
  | Best -> "best"
  | Mixed th -> Printf.sprintf "mixed:%g" th

let solver_name = function
  | Full a -> Cfr.algorithm_name a
  | Sampled { sampling; baseline = None } -> Mccfr.sampling_name sampling
  | Sampled { sampling; baseline = Some _ } ->
      "vr-" ^ Mccfr.sampling_name sampling
  | Public { baseline = None; _ } -> "pos"
  | Public { baseline = Some Mccfr.Predictive; _ } -> "pos-predictive"
  | Public { baseline = Some _; _ } -> "pos-learned"

type solution = { sigma : Strategy.t; touched : int; table : Table.t option }

let solve ?weighting ?warm ~seed solver iterations (module M : Pos.GAME) =
  let seeded table =
    Option.iter (fun src -> Table.transfer ~src ~dst:table) warm
  in
  match solver with
  | Full algorithm ->
      if Option.is_some warm then invalid_arg "Continual.solve: warm full CFR";
      let module C = Cfr.Make (M) in
      let t = C.create ~algorithm () in
      C.run t iterations;
      { sigma = C.average_strategy t; touched = C.touched t; table = None }
  | Sampled { sampling; baseline } ->
      let module S = Mccfr.Make (M) in
      let t = S.create ~seed ?weighting ?baseline sampling in
      seeded (S.table t);
      S.run t iterations;
      {
        sigma = S.average_strategy t;
        touched = S.touched t;
        table = Some (S.table t);
      }
  | Public { baseline; epsilon } ->
      let module P = Pos.Make (M) in
      let t = P.create ~seed ?weighting ~epsilon ?baseline () in
      seeded (P.table t);
      P.run t iterations;
      {
        sigma = P.average_strategy t;
        touched = P.touched t;
        table = Some (P.table t);
      }

module Make (G : GAME) = struct
  type entry = { h : G.history; reach : float; own : float }

  type state = {
    public : string option;
    frontier : entry array;
    alternatives : (string * float) list;
  }

  type result = {
    strategy : Strategy.t;
    blueprint : Strategy.t;
    resolves : int;
    touched : int;
  }

  type h = Top | Pick of int | Quit of int | In of G.history

  let initial =
    {
      public = None;
      frontier = [| { h = G.root; reach = 1.; own = 1. } |];
      alternatives = [];
    }

  let lift = function
    | Game.Terminal u -> Game.Terminal u
    | Chance outcomes -> Chance (List.map (fun (p, h) -> (p, In h)) outcomes)
    | Decision d ->
        Decision
          { d with actions = List.map (fun (a, h) -> (a, In h)) d.actions }

  let key o h = "~" ^ G.public h ^ ":" ^ G.observation o h

  let gadget mode o s =
    let key i = key o s.frontier.(i).h in
    let top, alt =
      match (s.public, mode) with
      | None, _ -> ([ (1., In G.root) ], [||])
      | Some _, Safe ->
          ( Array.to_list (Array.mapi (fun i e -> (e.reach, Pick i)) s.frontier),
            Array.init (Array.length s.frontier) (fun i ->
                Game.sign o *. List.assoc (key i) s.alternatives) )
      | Some _, Unsafe ->
          let w e = e.reach *. e.own in
          let z = Array.fold_left (fun z e -> z +. w e) 0. s.frontier in
          let w, z = if z > 0. then (w, z) else ((fun e -> e.reach), 1.) in
          ( Array.to_list s.frontier
            |> List.filter_map (fun e ->
                if w e > 0. then Some (w e /. z, In e.h) else None),
            [||] )
    in
    let module M = struct
      type history = h

      let name = G.name ^ "/gadget"
      let root = Top

      let node = function
        | Top -> Game.Chance top
        | Pick i ->
            Decision
              {
                player = o;
                infoset = key i;
                actions = [ ("t", Quit i); ("f", In s.frontier.(i).h) ];
              }
        | Quit i -> Terminal alt.(i)
        | In h -> lift (G.node h)

      let public = function
        | Top -> ""
        | Pick _ -> "~"
        | Quit _ -> "~t"
        | In h -> G.public h
    end in
    (module M : Pos.GAME)

  let probs sigma infoset actions =
    Strategy.probs sigma infoset ~n:(List.length actions)

  let rec value sigma h =
    match G.node h with
    | Game.Terminal u -> u
    | Chance outcomes ->
        List.fold_left (fun v (q, h) -> v +. (q *. value sigma h)) 0. outcomes
    | Decision { infoset; actions; _ } ->
        let pr = probs sigma infoset actions in
        List.fold_left
          (fun (v, i) (_, h) -> (v +. (pr.(i) *. value sigma h), i + 1))
          (0., 0) actions
        |> fst

  let best o sigma frontier =
    let members = Hashtbl.create 64 and choice = Hashtbl.create 64 in
    let rec collect h w =
      match G.node h with
      | Game.Terminal _ -> ()
      | Chance outcomes -> List.iter (fun (q, h) -> collect h (w *. q)) outcomes
      | Decision { player; infoset; actions } when player = o ->
          let prev =
            Option.value (Hashtbl.find_opt members infoset) ~default:[]
          in
          Hashtbl.replace members infoset ((h, w) :: prev);
          List.iter (fun (_, h) -> collect h w) actions
      | Decision { infoset; actions; _ } ->
          let pr = probs sigma infoset actions in
          List.iteri
            (fun i (_, h) -> if pr.(i) > 0. then collect h (w *. pr.(i)))
            actions
    in
    let rec v h =
      match G.node h with
      | Game.Terminal u -> Game.sign o *. u
      | Chance outcomes ->
          List.fold_left (fun acc (q, h) -> acc +. (q *. v h)) 0. outcomes
      | Decision { player; infoset; actions } when player = o ->
          v (snd (List.nth actions (choose infoset (List.length actions))))
      | Decision { infoset; actions; _ } ->
          let pr = probs sigma infoset actions in
          List.fold_left
            (fun (acc, i) (_, h) ->
              ((if pr.(i) > 0. then acc +. (pr.(i) *. v h) else acc), i + 1))
            (0., 0) actions
          |> fst
    and choose infoset n =
      match Hashtbl.find_opt choice infoset with
      | Some a -> a
      | None ->
          let totals = Array.make n 0. in
          List.iter
            (fun (h, w) ->
              match G.node h with
              | Game.Decision { actions; _ } ->
                  List.iteri
                    (fun i (_, h) -> totals.(i) <- totals.(i) +. (w *. v h))
                    actions
              | _ -> ())
            (Hashtbl.find members infoset);
          let a = ref 0 in
          Array.iteri (fun i x -> if x > totals.(!a) then a := i) totals;
          Hashtbl.replace choice infoset !a;
          !a
    in
    Array.iter (fun e -> collect e.h e.reach) frontier;
    Array.map (fun e -> v e.h) frontier

  let successors ?(values = Best) p sigma s =
    let o = Game.other p in
    let found = Hashtbl.create 16 in
    let rec go h reach own =
      match G.node h with
      | Game.Terminal _ -> ()
      | Chance outcomes ->
          List.iter (fun (q, h) -> go h (reach *. q) own) outcomes
      | Decision { player; _ } when player = p && Some (G.public h) <> s.public
        ->
          let k = G.public h in
          let prev = Option.value (Hashtbl.find_opt found k) ~default:[] in
          Hashtbl.replace found k ({ h; reach; own } :: prev)
      | Decision { player; infoset; actions } ->
          let pr = probs sigma infoset actions in
          List.iteri
            (fun i (_, h) ->
              if player = o then go h reach (own *. pr.(i))
              else if pr.(i) > 0. then go h (reach *. pr.(i)) own)
            actions
    in
    Array.iter (fun e -> go e.h e.reach e.own) s.frontier;
    Hashtbl.fold
      (fun k entries acc ->
        let z = List.fold_left (fun z e -> z +. e.reach) 0. entries in
        let frontier =
          List.rev entries |> Array.of_list
          |> Array.map (fun e -> { e with reach = e.reach /. z })
        in
        let average () =
          Array.map (fun e -> Game.sign o *. value sigma e.h) frontier
        in
        let u =
          match values with
          | Best -> best o sigma frontier
          | Average -> average ()
          | Mixed th ->
              let a = average () and b = best o sigma frontier in
              Array.mapi
                (fun i e -> if e.own < th then b.(i) else a.(i))
                frontier
        in
        let sums = Hashtbl.create 8 in
        Array.iteri
          (fun i e ->
            let j = key o e.h in
            let m, v =
              Option.value (Hashtbl.find_opt sums j) ~default:(0., 0.)
            in
            Hashtbl.replace sums j (m +. e.reach, v +. (e.reach *. u.(i))))
          frontier;
        let alternatives =
          Hashtbl.fold (fun j (m, v) acc -> (j, v /. m) :: acc) sums []
          |> List.sort compare
        in
        { public = Some k; frontier; alternatives } :: acc)
      found []
    |> List.sort (fun a b -> compare a.public b.public)

  let play ?gadget:(mode = Safe) ?values ?(keep = false) ?weighting ?(seed = 0)
      ?preplay solver ~iterations p =
    let o = Game.other p in
    let resolves = ref 0
    and touched = ref 0
    and strategy = ref Strategy.empty in
    let run warm s budget =
      let seed = Hashtbl.hash (seed, s.public) in
      let warm = if keep then warm else None in
      let r = solve ?weighting ?warm ~seed solver budget (gadget mode o s) in
      touched := !touched + r.touched;
      r
    in
    let rec visit warm s =
      let r = run warm s iterations in
      let sigma = r.sigma in
      incr resolves;
      Array.iter
        (fun e ->
          match G.node e.h with
          | Game.Decision { infoset; actions; _ } ->
              strategy :=
                Strategy.add infoset
                  ~actions:(Array.of_list (List.map fst actions))
                  ~probs:(probs sigma infoset actions)
                  !strategy
          | _ -> ())
        s.frontier;
      List.iter (visit r.table) (successors ?values p sigma s)
    in
    let pre = run None initial (Option.value preplay ~default:iterations) in
    let blueprint = pre.sigma in
    List.iter (visit pre.table) (successors ?values p blueprint initial);
    {
      strategy = !strategy;
      blueprint;
      resolves = !resolves;
      touched = !touched;
    }
end
