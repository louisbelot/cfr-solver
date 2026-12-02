open Multi_tree

type node =
  | Term of float array
  | Lot of float array * int array
  | Med of int * int array
  | Play of int * int * int * int array

type t = {
  tree : Multi_tree.t;
  nodes : node array;
  root : int;
  owners : int array;
  beliefs : int array array;
  first : int array;
  incoming : int list array;
  leaf : (int, int) Hashtbl.t;
  edges : int;
  prescriptions : int;
}

type result = { values : float array; vars : int; rows : int }

let slot_owner (tree : Multi_tree.t) =
  let o = Array.make (slots tree) 0 in
  Array.iteri
    (fun k p ->
      for s = tree.offset.(k) to tree.offset.(k + 1) - 1 do
        o.(s) <- p
      done)
    tree.owner;
  o

let augment concept (tree : Multi_tree.t) =
  let nodes = Dynarray.create () in
  let keys = Hashtbl.create 1024 and owners = Dynarray.create () in
  let infoset p key =
    match Hashtbl.find_opt keys (p, key) with
    | Some j -> j
    | None ->
        let j = Dynarray.length owners in
        Hashtbl.add keys (p, key) j;
        Dynarray.add_last owners p;
        j
  in
  let depth = Array.make (Array.length tree.keys) (-1) in
  let push d n =
    (match n with
    | Med (k, _) ->
        if depth.(k) < 0 then depth.(k) <- d
        else if depth.(k) <> d then invalid_arg "Corr_dag: game is not timeable"
    | _ -> ());
    Dynarray.add_last nodes n;
    Dynarray.length nodes - 1
  in
  let pass d c = push d (Lot ([| 1. |], [| c |])) in
  let slot = slot_owner tree in
  let culprit tau =
    match concept with
    | Efce_lp.Efce -> slot.(tau)
    | Efcce -> tree.owner.(tau)
    | Nfcce -> tau
  in
  let mine tau i = tau >= 0 && culprit tau = i in
  let rec efce node tau d =
    match node with
    | Leaf u -> push d (Term u)
    | Chance (p, ch) ->
        push d
          (Lot (p, Array.map (fun c -> pass (d + 1) (efce c tau (d + 2))) ch))
    | Decision (k, ch) ->
        let i = tree.owner.(k) in
        if mine tau i then
          let j = infoset i (k, -1, tau) in
          pass d
            (push (d + 1)
               (Play (i, j, -1, Array.map (fun c -> efce c tau (d + 2)) ch)))
        else
          push d
            (Med
               ( k,
                 Array.mapi
                   (fun a c ->
                     if tau >= 0 then pass (d + 1) (efce c tau (d + 2))
                     else
                       let j = infoset i (k, a, -1) in
                       push (d + 1)
                         (Play
                            ( i,
                              j,
                              a,
                              Array.mapi
                                (fun a' c' ->
                                  efce c'
                                    (if a' = a then -1 else tree.offset.(k) + a)
                                    (d + 2))
                                ch )))
                   ch ))
  in
  let rec efcce node tau d =
    match node with
    | Leaf u -> push d (Term u)
    | Chance (p, ch) ->
        push d
          (Lot (p, Array.map (fun c -> pass (d + 1) (efcce c tau (d + 2))) ch))
    | Decision (k, ch) ->
        let i = tree.owner.(k) in
        let below tau = Array.map (fun c -> efcce c tau (d + 2)) ch in
        if tau < 0 then
          let stay = push (d + 1) (Med (k, below (-1))) in
          let leave =
            push (d + 1) (Play (i, infoset i (k, -1, k), -1, below k))
          in
          push d (Play (i, infoset i (k, -2, -1), 0, [| stay; leave |]))
        else if mine tau i then
          pass d
            (push (d + 1) (Play (i, infoset i (k, -1, tau), -1, below tau)))
        else pass d (push (d + 1) (Med (k, below tau)))
  in
  let rec nfcce node tau d =
    match node with
    | Leaf u -> push d (Term u)
    | Chance (p, ch) ->
        push d (Lot (p, Array.map (fun c -> nfcce c tau (d + 1)) ch))
    | Decision (k, ch) ->
        let i = tree.owner.(k) in
        let below = Array.map (fun c -> nfcce c tau (d + 1)) ch in
        if tau = i then push d (Play (i, infoset i (k, -1, tau), -1, below))
        else push d (Med (k, below))
  in
  let n = tree.players in
  let root =
    match concept with
    | Efce_lp.Efce -> efce tree.root (-1) 0
    | Efcce -> efcce tree.root (-1) 0
    | Nfcce ->
        let rec deviate i l =
          if l = n then nfcce tree.root i n else pass l (deviate i (l + 1))
        in
        let rec pre i =
          if i = n then nfcce tree.root (-1) n
          else
            let stay = pre (i + 1) in
            let leave = deviate i (i + 1) in
            push i (Play (i, infoset i (-1, -2, -1), 0, [| stay; leave |]))
        in
        pre 0
  in
  (Dynarray.to_array nodes, root, Dynarray.to_array owners)

let merge arrays =
  match List.filter (fun a -> Array.length a > 0) arrays with
  | [] -> [||]
  | [ a ] -> a
  | l ->
      let all = Array.concat l in
      Array.sort compare all;
      let out = Dynarray.create () in
      Array.iter
        (fun x ->
          if Dynarray.is_empty out || Dynarray.get_last out <> x then
            Dynarray.add_last out x)
        all;
      Dynarray.to_array out

let children = function
  | Term _ -> [||]
  | Lot (_, ch) | Med (_, ch) | Play (_, _, _, ch) -> ch

let below nodes =
  let s = Array.make (Array.length nodes) [||] in
  Array.iteri
    (fun x n ->
      let parts = Array.to_list (Array.map (fun c -> s.(c)) (children n)) in
      s.(x) <-
        (match n with
        | Med (k, _) -> merge ([| k |] :: parts)
        | _ -> merge parts))
    nodes;
  s

module Sets = Hashtbl.Make (struct
  type t = int array

  let equal = ( = )
  let hash a = Array.fold_left (fun h x -> (h * 31) + x + 1) 7 a land max_int
end)

let build ?(concept = Efce_lp.Efce) (tree : Multi_tree.t) =
  let nodes, root, owners = augment concept tree in
  let s = below nodes in
  let infosets = Array.length tree.keys in
  let beliefs = Dynarray.create () and incoming = Dynarray.create () in
  let ids = Sets.create 4096 in
  let belief set e =
    match Sets.find_opt ids set with
    | Some b -> Dynarray.set incoming b (e :: Dynarray.get incoming b)
    | None ->
        Sets.add ids set (Dynarray.length beliefs);
        Dynarray.add_last beliefs set;
        Dynarray.add_last incoming (if e < 0 then [] else [ e ])
  in
  belief [| root |] (-1);
  let first = Dynarray.create () and leaf = Hashtbl.create 4096 in
  let edges = ref 0 and prescriptions = ref 0 in
  let mark = Array.make infosets (-1) and index = Array.make infosets 0 in
  let seen = Array.make infosets (-1) and owner = Array.make infosets 0 in
  let stamp = ref 0 in
  let b = ref 0 in
  while !b < Dynarray.length beliefs do
    let set = Dynarray.get beliefs !b in
    Dynarray.add_last first !edges;
    (match set with
    | [| x |] when match nodes.(x) with Term _ -> true | _ -> false ->
        Hashtbl.replace leaf x !b
    | _ ->
        let ks = Dynarray.create () in
        Array.iter
          (fun x ->
            match nodes.(x) with
            | Med (k, ch) when mark.(k) <> !b ->
                mark.(k) <- !b;
                index.(k) <- Dynarray.length ks;
                Dynarray.add_last ks (Array.length ch)
            | _ -> ())
          set;
        let radix = Dynarray.to_array ks in
        let total = Array.fold_left ( * ) 1 radix in
        if Array.length radix > 0 then prescriptions := !prescriptions + total;
        let digit = Array.make (Array.length radix) 0 in
        for p = 0 to total - 1 do
          let e = !edges in
          incr edges;
          let r = ref p in
          Array.iteri
            (fun j w ->
              digit.(j) <- !r mod w;
              r := !r / w)
            radix;
          let obs = Dynarray.create () in
          Array.iter
            (fun x ->
              match nodes.(x) with
              | Med (k, ch) -> Dynarray.add_last obs ch.(digit.(index.(k)))
              | n -> Array.iter (Dynarray.add_last obs) (children n))
            set;
          let obs = Dynarray.to_array obs in
          let m = Array.length obs in
          let up = Array.init m Fun.id in
          let rec find i = if up.(i) = i then i else find up.(i) in
          incr stamp;
          Array.iteri
            (fun i x ->
              Array.iter
                (fun k ->
                  if seen.(k) = !stamp then begin
                    let a = find i and c = find owner.(k) in
                    if a <> c then up.(max a c) <- min a c
                  end
                  else begin
                    seen.(k) <- !stamp;
                    owner.(k) <- i
                  end)
                s.(x))
            obs;
          let groups = Hashtbl.create 8 in
          Array.iteri
            (fun i x ->
              let r = find i in
              Hashtbl.replace groups r
                (x :: Option.value ~default:[] (Hashtbl.find_opt groups r)))
            obs;
          let comps =
            Hashtbl.fold (fun r l acc -> (r, l) :: acc) groups []
            |> List.sort compare
          in
          List.iter
            (fun (_, l) ->
              let a = Array.of_list l in
              Array.sort compare a;
              belief a e)
            comps
        done);
    incr b
  done;
  Dynarray.add_last first !edges;
  {
    tree;
    nodes;
    root;
    owners;
    beliefs = Dynarray.to_array beliefs;
    first = Dynarray.to_array first;
    incoming = Dynarray.to_array incoming;
    leaf;
    edges = !edges;
    prescriptions = !prescriptions;
  }

let augmented t = Array.length t.nodes
let beliefs t = Array.length t.beliefs
let edges t = t.edges
let prescriptions t = t.prescriptions

let complexity (tree : Multi_tree.t) =
  let n = tree.players in
  let level = Dynarray.create () and parent = Dynarray.create () in
  let last = Dynarray.create () and info = Dynarray.create () in
  let rec go node d up seen =
    let h = Dynarray.length level in
    Dynarray.add_last level d;
    Dynarray.add_last parent up;
    let seen, k =
      match node with
      | Decision (k, _) ->
          let s = Array.copy seen in
          s.(tree.owner.(k)) <- k;
          (s, k)
      | _ -> (seen, -1)
    in
    Dynarray.add_last last seen;
    Dynarray.add_last info k;
    match node with
    | Leaf _ -> ()
    | Chance (_, ch) | Decision (_, ch) ->
        Array.iter (fun c -> go c (d + 1) h seen) ch
  in
  go tree.root 0 (-1) (Array.make n (-1));
  let size = Dynarray.length level in
  let up = Array.init size Fun.id in
  let rec find i = if up.(i) = i then i else find up.(i) in
  let rep = Hashtbl.create 4096 in
  for h = 0 to size - 1 do
    let k = Dynarray.get info h in
    if k >= 0 then begin
      let a = ref h in
      while !a >= 0 do
        let key = (Dynarray.get level !a, k) in
        (match Hashtbl.find_opt rep key with
        | None -> Hashtbl.add rep key !a
        | Some r ->
            let x = find !a and y = find r in
            if x <> y then up.(max x y) <- min x y);
        a := Dynarray.get parent !a
      done
    end
  done;
  let states = Hashtbl.create 4096 in
  for h = 0 to size - 1 do
    let r = find h in
    let set =
      Option.value ~default:(Hashtbl.create 4) (Hashtbl.find_opt states r)
    in
    Array.iter
      (fun k -> if k >= 0 then Hashtbl.replace set k ())
      (Dynarray.get last h);
    Hashtbl.replace states r set
  done;
  Hashtbl.fold (fun _ set k -> max k (Hashtbl.length set)) states 0

let chain = 4

let combine coeffs =
  let acc = Hashtbl.create 16 in
  List.iter
    (fun (v, c) ->
      Hashtbl.replace acc v
        (c +. Option.value ~default:0. (Hashtbl.find_opt acc v)))
    coeffs;
  Hashtbl.fold
    (fun v c l -> if c = 0. then l else (v, Rat.of_float c) :: l)
    acc []
  |> List.sort compare

type basic = Surplus | Artificial | Dual of int * bool
type term = X of int * float | V of int * float

let problem ?(objective = Efce_lp.Welfare) t =
  let nodes = t.nodes in
  let expr = Array.make t.edges [] and level = Dynarray.create () in
  let fresh x =
    Dynarray.add_last level x;
    [ (Dynarray.length level - 1, 1.) ]
  in
  let rows = Dynarray.create () and hint = Dynarray.create () in
  let row coeffs rel rhs basic =
    Dynarray.add_last rows { Lp.coeffs = combine coeffs; rel; rhs };
    Dynarray.add_last hint basic
  in
  let at =
    List.fold_left (fun s (v, c) -> s +. (c *. Dynarray.get level v)) 0.
  in
  let inflow b = List.concat_map (fun e -> expr.(e)) t.incoming.(b) in
  Array.iteri
    (fun b _ ->
      let lo = t.first.(b) and hi = t.first.(b + 1) in
      let ins = inflow b in
      if hi - lo = 1 && b > 0 && List.length ins <= chain then expr.(lo) <- ins
      else if hi > lo then begin
        let mass = if b = 0 then 1. else at ins in
        for e = lo to hi - 1 do
          expr.(e) <- fresh (if e = lo then mass else 0.)
        done;
        let out =
          List.concat_map (fun e -> expr.(e)) (List.init (hi - lo) (( + ) lo))
        in
        let basic = fst (List.hd expr.(lo)) in
        if b = 0 then row out Lp.Eq Rat.one basic
        else
          row (out @ List.map (fun (v, c) -> (v, -.c)) ins) Lp.Eq Rat.zero basic
      end)
    t.beliefs;
  let flows = Dynarray.length level in
  let xi x c =
    List.map (fun (v, k) -> (v, k *. c)) (inflow (Hashtbl.find t.leaf x))
  in
  let obedient = ref [] in
  let rec obey x p =
    match nodes.(x) with
    | Term u -> obedient := (x, p, u) :: !obedient
    | Lot (pr, ch) -> Array.iteri (fun j c -> obey c (p *. pr.(j))) ch
    | Med (_, ch) -> Array.iter (fun c -> obey c p) ch
    | Play (_, _, ob, ch) -> obey ch.(ob) p
  in
  obey t.root 1.;
  let n = t.tree.players in
  let infos = Array.length t.owners in
  let parent = Array.make infos (-2) and base = Array.make infos 0 in
  let width = Array.make infos 0 and dual = Array.make infos 0 in
  let worth = Array.make infos 0. and seqs = ref 0 and duals = ref 0 in
  let deferred = ref [] in
  for i = 0 to n - 1 do
    let terms = Hashtbl.create 1024 and kids = Hashtbl.create 1024 in
    let push tbl k x =
      Hashtbl.replace tbl k
        (x :: Option.value ~default:[] (Hashtbl.find_opt tbl k))
    in
    let get tbl k = Option.value ~default:[] (Hashtbl.find_opt tbl k) in
    let mine = ref [] in
    let rec go x p s =
      match nodes.(x) with
      | Term u -> if u.(i) <> 0. then push terms s (x, p *. u.(i))
      | Lot (pr, ch) -> Array.iteri (fun j c -> go c (p *. pr.(j)) s) ch
      | Med (_, ch) -> Array.iter (fun c -> go c p s) ch
      | Play (j, _, ob, ch) when j <> i ->
          if ob < 0 then invalid_arg "Corr_dag: deviation of another player";
          go ch.(ob) p s
      | Play (_, inf, _, ch) ->
          if parent.(inf) = -2 then begin
            parent.(inf) <- s;
            width.(inf) <- Array.length ch;
            base.(inf) <- !seqs;
            seqs := !seqs + Array.length ch;
            dual.(inf) <- !duals;
            incr duals;
            push kids s inf;
            mine := inf :: !mine
          end
          else if parent.(inf) <> s then
            invalid_arg "Corr_dag: augmented game lacks perfect recall";
          Array.iteri (fun b c -> go c p (base.(inf) + b)) ch
    in
    go t.root 1. (-1);
    let gain s =
      List.fold_left (fun a inf -> a +. worth.(inf)) 0. (get kids s)
      +. List.fold_left
           (fun a (x, c) -> a +. (c *. at (xi x 1.)))
           0. (get terms s)
    in
    let rest s =
      List.map (fun inf -> V (inf, -1.)) (get kids s)
      @ List.concat_map
          (fun (x, c) -> List.map (fun (v, k) -> X (v, k)) (xi x (-.c)))
          (get terms s)
    in
    List.iter
      (fun inf ->
        let q = Array.init width.(inf) (fun b -> gain (base.(inf) + b)) in
        let best = ref 0 in
        Array.iteri (fun b x -> if x > q.(!best) then best := b) q;
        worth.(inf) <- q.(!best);
        for b = 0 to width.(inf) - 1 do
          let basic =
            if b <> !best then Surplus else Dual (inf, worth.(inf) < 0.)
          in
          deferred := (V (inf, 1.) :: rest (base.(inf) + b), basic) :: !deferred
        done)
      !mine;
    let lhs =
      List.concat_map
        (fun (x, p, u) -> List.map (fun (v, k) -> X (v, k)) (xi x (p *. u.(i))))
        !obedient
      @ rest (-1)
    in
    let slack =
      List.fold_left
        (fun a (x, p, u) -> a +. (p *. u.(i) *. at (xi x 1.)))
        0. !obedient
      -. gain (-1)
    in
    deferred :=
      (lhs, if slack >= -1e-12 then Surplus else Artificial) :: !deferred
  done;
  let column inf = flows + (2 * dual.(inf)) in
  List.iter
    (fun (terms, basic) ->
      let coeffs =
        List.concat_map
          (function
            | X (v, c) -> [ (v, c) ]
            | V (inf, c) -> [ (column inf, c); (column inf + 1, -.c) ])
          terms
      in
      let basic =
        match basic with
        | Surplus -> -2
        | Artificial -> -1
        | Dual (inf, negative) -> column inf + if negative then 1 else 0
      in
      row coeffs Lp.Ge Rat.zero basic)
    (List.rev !deferred);
  let vars = flows + (2 * !duals) in
  let weight u =
    match objective with
    | Efce_lp.Welfare -> Array.fold_left ( +. ) 0. u
    | Player i -> u.(i)
  in
  let goal =
    combine (List.concat_map (fun (x, p, u) -> xi x (p *. weight u)) !obedient)
  in
  let values x =
    let out = Array.make n 0. in
    List.iter
      (fun (leaf, p, u) ->
        let w =
          List.fold_left (fun s (v, c) -> s +. (c *. x.(v))) 0. (xi leaf p)
        in
        Array.iteri (fun i ui -> out.(i) <- out.(i) +. (w *. ui)) u)
      !obedient;
    out
  in
  (vars, flows, goal, Dynarray.to_list rows, Dynarray.to_array hint, values)

let solve ?(exact = false) ?objective t =
  let vars, _, goal, rows, hint, values = problem ?objective t in
  let x =
    if exact then
      match Lp.maximize ~hint ~vars goal rows with
      | Optimal { x; _ } -> Some (Array.map Rat.to_float x)
      | Infeasible | Unbounded -> None
    else
      let r = Lp.revised_float ~hint ~vars goal rows in
      if r.status = Fsimplex.Optimal then Some r.x else None
  in
  Option.map (fun x -> { values = values x; vars; rows = List.length rows }) x

let size ?objective t =
  let vars, flows, _, rows, _, _ = problem ?objective t in
  (vars, flows, List.length rows)

let program ?objective t =
  let vars, _, goal, rows, hint, _ = problem ?objective t in
  (vars, goal, rows, hint)
