type 'a query = Leduc_tree.position -> float array -> float array -> 'a

let record ?(every = 1) make =
  let seen = ref [] and calls = ref 0 in
  let wrap () =
    let f = make () in
    fun at q0 q1 ->
      incr calls;
      let mass r = Array.fold_left ( +. ) 0. r > 0. in
      if !calls mod every = 0 && mass q0 && mass q1 then
        seen :=
          { Value_net.at; q0 = Array.copy q0; q1 = Array.copy q1 } :: !seen;
      f at q0 q1
  in
  (wrap, fun () -> Array.of_list (List.rev !seen))

let situations ?every ?query deck ~iterations make =
  let leaf, seen = record ?every make in
  ignore (Deepstack.both ~leaf ?query deck ~iterations);
  seen ()

let solved_situations ?every deck ~iterations ~leaf make =
  let solver, seen = record ?every make in
  ignore (Deepstack.both ~leaf ~solver ~query:Solved deck ~iterations);
  seen ()
