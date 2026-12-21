(* SPDX-FileCopyrightText: © 2026 Ricardo Mapurunga Junior *)
(* SPDX-FileCopyrightText: © 2026 Xaver Hellauer <xaver@hellauer.bayern> *)
(* SPDX-FileCopyrightText: © 2026 Grok <grok@x.ai> *)
(* SPDX-License-Identifier: 0BSD *)

(* woat — Wayland obstinate asymmetric tiler.
   A river window manager with xoat's three static spots.
   Edit the values in the Config section; the rest is policy. *)

open Eio.Std
open Wayland.Wayland_client
open River
module River_window_manager = River_window_management_v1_client.River_window_manager_v1
module River_window = River_window_management_v1_client.River_window_v1
module River_xkb_bindings = River_xkb_bindings_v1_client.River_xkb_bindings_v1
module River_xkb_binding = River_xkb_bindings_v1_client.River_xkb_binding_v1
module River_seat = River_window_management_v1_client.River_seat_v1
module River_output = River_window_management_v1_client.River_output_v1
module River_node = River_window_management_v1_client.River_node_v1
module Edges = River_window.Edges
module Mods = River_seat.Modifiers
module Caps = River_window.Capabilities

module Config = struct
  (* Same three layouts as xoat's config.h. Further outputs reuse the last. *)
  type spot_start =
    | Smart
    | Current
    | Fixed of Layout.spot

  type monitor =
    { spot_start : spot_start
    ; layout : Layout.config
    }

  let left = Layout.Align.Left

  let monitors =
    [| { spot_start = Smart
       ; layout = { spot1_align = left; spot1_width_pct = 60; spot2_height_pct = 50 }
       }
     ; { spot_start = Smart
       ; layout = { spot1_align = left; spot1_width_pct = 60; spot2_height_pct = 60 }
       }
     ; { spot_start = Smart
       ; layout = { spot1_align = left; spot1_width_pct = 60; spot2_height_pct = 60 }
       }
    |]
  ;;

  let monitor i =
    let n = Array.length monitors in
    if i < n
    then monitors.(i)
    else
      { spot_start = Smart
      ; layout = { spot1_align = left; spot1_width_pct = 60; spot2_height_pct = 60 }
      }
  ;;

  let border_width = 1l

  (* 8-bit sRGB expanded to river's 32-bit premultiplied channels. *)
  let channel c = Int32.mul (Int32.of_int c) 0x01010101l
  let color r g b = channel r, channel g, channel b, 0xffffffffl
  let border_focus = color 0x41 0x69 0xE1 (* Royal Blue *)
  let border_blur = color 0xA9 0xA9 0xA9 (* Dark Gray *)

  (* Wayland stand-ins for dmenu_run and the commented-out xterm binding. *)
  let launcher = [| "fuzzel" |]
  let terminal = [| "foot" |]
  let menu = [| "fuzzel"; "--dmenu" |]
end

type command =
  | Focus_dir of Layout.dir
  | Move_dir of Layout.dir
  | Focus_output of int
  | Move_output of int
  | Flip_top
  | Cycle
  | Raise_nth of int
  | Close
  | Fullscreen
  | Maximize
  | Max_vert
  | Max_horz
  | Toggle_above
  | Launch of string array
  | Menu
  | Exit

type window =
  { proxy : [ `V4 ] River_window.t
  ; node : [ `V4 ] River_node.t
  ; mutable x : int32
  ; mutable y : int32
  ; mutable width : int32
  ; mutable height : int32
  ; mutable hint_min_w : int32
  ; mutable hint_min_h : int32
  ; mutable hint_max_w : int32
  ; mutable hint_max_h : int32
  ; mutable title : string option
  ; mutable app_id : string option
  ; mutable parent : window option
  ; mutable spot : Layout.spot
  ; mutable output : output option
  ; mutable natural_w : int32
  ; mutable natural_h : int32
  ; mutable have_natural : bool
  ; mutable placed : bool
  ; mutable proposed : int32 * int32
  ; mutable closed : bool
  ; mutable fullscreen : bool
  ; mutable want_fullscreen : bool
  ; mutable maximized : bool
  ; mutable max_v : bool
  ; mutable max_h : bool
  ; mutable above : bool
  ; mutable ssd : bool
  ; mutable caps_set : bool
  ; mutable tiled_edges : Edges.t option
  ; mutable told_fullscreen : bool
  ; mutable told_maximized : bool
  ; mutable pointer_move_requested : seat option
  ; mutable pointer_resize_requested : seat option
  ; mutable pointer_resize_edges : Edges.t
  }

and seat_op =
  | NoOp
  | Move of
      { window : window
      ; start_x : int32
      ; start_y : int32
      }
  | Resize of
      { window : window
      ; start_x : int32
      ; start_y : int32
      ; start_width : int32
      ; start_height : int32
      ; edges : Edges.t
      }

and xkb_binding = { proxy : [ `V2 ] River_xkb_binding.t }

and seat =
  { proxy : [ `V4 ] River_seat.t
  ; mutable init : bool
  ; mutable removed : bool
  ; mutable pointer_x : int32
  ; mutable pointer_y : int32
  ; mutable have_pointer : bool
  ; mutable pending_focus : window option
  ; mutable warp : bool
  ; mutable commands : command list
  ; mutable op : seat_op
  ; mutable op_delta : int32 * int32
  ; mutable op_release : bool
  ; mutable bindings : xkb_binding list
  }

and output =
  { proxy : [ `V4 ] River_output.t
  ; mutable removed : bool
  ; mutable x : int32
  ; mutable y : int32
  ; mutable w : int32
  ; mutable h : int32
  ; stacks : window list array
  }

type window_manager =
  { mutable wm_proxy : [ `V4 ] River_window_manager.t option
  ; mutable xkb_proxy : [ `V2 ] River_xkb_bindings.t option
  ; mutable outputs : output list
  ; mutable windows : window list
  ; mutable seats : seat list
  ; mutable current_output : output option
  ; mutable current_spot : Layout.spot
  ; mutable focused : window option
  ; mutable needs_manage : bool
  ; mutable menu_windows : window list
  }

type 'a my_user_data =
  | Window : window -> [ `River_window_v1 ] my_user_data
  | Output : output -> [ `River_output_v1 ] my_user_data
  | Seat : seat -> [ `River_seat_v1 ] my_user_data
  | XkbBinding : seat * command -> [ `River_xkb_binding_v1 ] my_user_data

type ('a, 'role) Wayland.S.user_data +=
  | My_user_data : 'a my_user_data -> ('a, [ `Client ]) Wayland.S.user_data

let user_data (proxy : ('a, _, 'role) Wayland.Proxy.t) : 'a my_user_data =
  match Wayland.Proxy.user_data proxy with
  | My_user_data x -> x
  | Wayland.S.No_data -> Fmt.failwith "No data attached to %a!" Wayland.Proxy.pp proxy
  | _ -> Fmt.failwith "Unexpected data attached to %a!" Wayland.Proxy.pp proxy
;;

let wm : window_manager =
  { wm_proxy = None
  ; xkb_proxy = None
  ; outputs = []
  ; windows = []
  ; seats = []
  ; current_output = None
  ; current_spot = Layout.Spot1
  ; focused = None
  ; needs_manage = false
  ; menu_windows = []
  }
;;

let option_is value = function
  | Some v -> v == value
  | None -> false
;;

let spot_index = function
  | Layout.Spot1 -> 0
  | Layout.Spot2 -> 1
  | Layout.Spot3 -> 2
;;

let edges_or a b = Edges.of_int32 (Int32.logor (Edges.to_int32 a) (Edges.to_int32 b))

let edges_all =
  List.fold_left edges_or Edges.none [ Edges.top; Edges.bottom; Edges.left; Edges.right ]
;;

let mods_or a b = Mods.of_int32 (Int32.logor (Mods.to_int32 a) (Mods.to_int32 b))
let caps_or a b = Caps.of_int32 (Int32.logor (Caps.to_int32 a) (Caps.to_int32 b))
let super = Mods.mod4
let super_shift = mods_or Mods.mod4 Mods.shift
let keysym k = Int32.of_int (Xkbcommon.Keysym.to_int k)
let i32 = Int32.of_int
let to_int = Int32.to_int

let output_box (o : output) : Layout.box =
  { x = to_int o.x; y = to_int o.y; w = to_int o.w; h = to_int o.h }
;;

let live_outputs () =
  wm.outputs
  |> List.filter (fun (o : output) -> (not o.removed) && o.w > 0l && o.h > 0l)
  |> List.sort (fun (a : output) (b : output) ->
    let c = Int32.compare a.x b.x in
    if c <> 0 then c else Int32.compare a.y b.y)
;;

let output_index (output : output) =
  let rec loop i = function
    | [] -> 0
    | o :: _ when o == output -> i
    | _ :: rest -> loop (i + 1) rest
  in
  loop 0 (live_outputs ())
;;

let layout_of (output : output) = (Config.monitor (output_index output)).layout

let drop_from_stacks (window : window) =
  List.iter
    (fun (output : output) ->
       Array.iteri
         (fun i stack -> output.stacks.(i) <- List.filter (fun w -> w != window) stack)
         output.stacks)
    wm.outputs
;;

let push_top (output : output) spot (window : window) =
  drop_from_stacks window;
  let i = spot_index spot in
  output.stacks.(i) <- window :: output.stacks.(i);
  window.output <- Some output;
  window.spot <- spot
;;

let is_dialog (window : window) = Option.is_some window.parent

let top_of (output : output) spot =
  match output.stacks.(spot_index spot) with
  | w :: _ -> Some w
  | [] -> None
;;

let considered_spot (window : window) =
  if window.fullscreen then Layout.Spot1 else window.spot
;;

let spawn sw mgr argv =
  try ignore (Eio.Process.spawn ~sw mgr (Array.to_list argv)) with
  | _ -> ()
;;

let read_menu sw mgr =
  let text =
    let buf = Buffer.create 256 in
    List.iteri
      (fun i (w : window) ->
         let title =
           match w.title with
           | Some t when t <> "" -> t
           | _ ->
             (match w.app_id with
              | Some id when id <> "" -> id
              | _ -> "window")
         in
         Printf.bprintf buf "%d %s\n" i title)
      wm.menu_windows;
    Buffer.contents buf
  in
  let windows = wm.menu_windows in
  Fiber.fork ~sw (fun () ->
    let stdout = Buffer.create 64 in
    let result =
      try
        Eio.Process.run
          mgr
          ~stdin:(Eio.Flow.string_source text)
          ~stdout:(Eio.Flow.buffer_sink stdout)
          (Array.to_list Config.menu);
        Some (Buffer.contents stdout)
      with
      | _ -> None
    in
    match result with
    | None -> ()
    | Some line ->
      let idx =
        try Scanf.sscanf (String.trim line) "%d" Fun.id with
        | _ -> -1
      in
      (match List.nth_opt windows idx with
       | Some window when not window.closed ->
         wm.needs_manage <- true;
         List.iter (fun (seat : seat) -> seat.pending_focus <- Some window) wm.seats;
         (match wm.wm_proxy with
          | Some proxy -> River_window_manager.manage_dirty proxy
          | None -> ())
       | _ -> ()))
;;

let destroy_outputs () =
  let removed, rest = List.partition (fun (o : output) -> o.removed) wm.outputs in
  wm.outputs <- rest;
  List.iter
    (fun output ->
       if option_is output wm.current_output then wm.current_output <- None;
       Array.iter (List.iter (fun (w : window) -> w.output <- None)) output.stacks;
       River_output.destroy output.proxy;
       Wayland.Proxy.delete output.proxy)
    removed
;;

let destroy_windows () =
  let removed, rest = List.partition (fun (w : window) -> w.closed) wm.windows in
  wm.windows <- rest;
  List.iter
    (fun window ->
       drop_from_stacks window;
       List.iter
         (fun (other : window) ->
            if option_is window other.parent then other.parent <- None)
         wm.windows;
       if option_is window wm.focused then wm.focused <- None;
       List.iter
         (fun (seat : seat) ->
            if option_is window seat.pending_focus then seat.pending_focus <- None;
            match seat.op with
            | (Move { window = w; _ } | Resize { window = w; _ }) when w == window ->
              seat.op <- NoOp;
              River_seat.op_end seat.proxy
            | _ -> ())
         wm.seats;
       River_window.destroy window.proxy;
       Wayland.Proxy.delete window.proxy)
    removed
;;

let destroy_seats () =
  let removed, rest = List.partition (fun (s : seat) -> s.removed) wm.seats in
  List.iter
    (fun seat ->
       List.iter
         (fun (b : xkb_binding) -> River_xkb_binding.destroy b.proxy)
         seat.bindings;
       River_seat.destroy seat.proxy;
       Wayland.Proxy.delete seat.proxy)
    removed;
  wm.seats <- rest
;;

let xkb_binding_listener (seat : seat) action =
  object
    inherit [_] River_xkb_binding.v2
    method user_data = My_user_data (XkbBinding (seat, action))
    method bind_version = `V2

    method on_pressed data =
      let (XkbBinding (seat, action)) = user_data data in
      seat.commands <- seat.commands @ [ action ]

    method on_stop_repeat _ = ()
    method on_released _ = ()
  end
;;

let create_xkb_binding xkb (seat : seat) modifiers keysym action =
  let proxy =
    River_xkb_bindings.get_xkb_binding
      xkb
      (xkb_binding_listener seat action)
      ~seat:seat.proxy
      ~keysym
      ~modifiers
  in
  River_xkb_binding.enable proxy;
  { proxy }
;;

let keysym_num n =
  let open Xkbcommon.Keysym in
  match n with
  | 0 -> K_1
  | 1 -> K_2
  | 2 -> K_3
  | 3 -> K_4
  | 4 -> K_5
  | 5 -> K_6
  | 6 -> K_7
  | 7 -> K_8
  | _ -> K_9
;;

let init_seats seats =
  let open Xkbcommon.Keysym in
  let xkb = Option.get wm.xkb_proxy in
  let bind seat mods sym action = create_xkb_binding xkb seat mods (keysym sym) action in
  let dirs =
    [ K_Left, Layout.Left; K_Right, Layout.Right; K_Up, Layout.Up; K_Down, Layout.Down ]
  in
  List.filter (fun (s : seat) -> s.init) seats
  |> List.iter (fun (seat : seat) ->
    seat.init <- false;
    let keys =
      List.map (fun (sym, dir) -> bind seat super sym (Focus_dir dir)) dirs
      @ List.map (fun (sym, dir) -> bind seat super_shift sym (Move_dir dir)) dirs
      @ [ bind seat super K_Tab Flip_top
        ; bind seat super K_grave Cycle
        ; bind seat super K_Escape Close
        ; bind seat super K_f Fullscreen
        ; bind seat super K_v Max_vert
        ; bind seat super K_h Max_horz
        ; bind seat super K_m Maximize
        ; bind seat super K_a Toggle_above
        ; bind seat super K_x (Launch Config.launcher)
        ; bind seat super K_Return (Launch Config.terminal)
        ; bind seat super K_Menu Menu
        ; bind seat super K_Next (Focus_output 1)
        ; bind seat super K_Prior (Focus_output (-1))
        ; bind seat super_shift K_Next (Move_output 1)
        ; bind seat super_shift K_Prior (Move_output (-1))
        ; bind seat super_shift K_Escape Exit
        ]
      @ List.init 9 (fun n -> bind seat super (keysym_num n) (Raise_nth n))
    in
    seat.bindings <- keys)
;;

let ensure_current_output () =
  match wm.current_output with
  | Some (o : output) when (not o.removed) && o.w > 0l -> ()
  | _ ->
    wm.current_output
    <- (match live_outputs () with
        | o :: _ -> Some o
        | [] -> None)
;;

let drop_fullscreen ~keep =
  List.iter
    (fun (w : window) ->
       let keeping =
         match keep with
         | Some k -> k == w
         | None -> false
       in
       if (not keeping) && w.want_fullscreen
       then (
         w.want_fullscreen <- false;
         w.proposed <- -1l, -1l))
    wm.windows
;;

let focus (window : window) ~warp =
  drop_fullscreen ~keep:(Some window);
  wm.focused <- Some window;
  (match window.output with
   | Some output -> wm.current_output <- Some output
   | None -> ());
  wm.current_spot <- considered_spot window;
  if warp then List.iter (fun (s : seat) -> s.warp <- true) wm.seats
;;

let focus_top (output : output) spot ~warp =
  match top_of output spot with
  | Some window -> focus window ~warp
  | None ->
    drop_fullscreen ~keep:None;
    wm.focused <- None;
    wm.current_output <- Some output;
    wm.current_spot <- spot;
    if warp then List.iter (fun (s : seat) -> s.warp <- true) wm.seats
;;

let focus_output (output : output) ~warp =
  let spot = wm.current_spot in
  if Option.is_some (top_of output spot)
  then focus_top output spot ~warp
  else (
    let rec find = function
      | [] -> focus_top output spot ~warp
      | s :: rest ->
        if Option.is_some (top_of output s) then focus_top output s ~warp else find rest
    in
    find [ Layout.Spot1; Layout.Spot2; Layout.Spot3 ])
;;

let place_new (window : window) =
  ensure_current_output ();
  match wm.current_output with
  | None -> ()
  | Some output ->
    let config = layout_of output in
    let spec = Config.monitor (output_index output) in
    let spot =
      match spec.spot_start with
      | Fixed s -> s
      | Current -> wm.current_spot
      | Smart ->
        Layout.smart_spot
          ~output:(output_box output)
          ~config
          ~width:(to_int window.natural_w)
          ~height:(to_int window.natural_h)
    in
    push_top output spot window;
    window.placed <- true;
    focus window ~warp:false
;;

let retile_parented () =
  List.iter
    (fun (window : window) ->
       if is_dialog window
       then (
         drop_from_stacks window;
         window.placed <- true;
         match window.parent with
         | Some parent ->
           window.output <- parent.output;
           window.spot <- parent.spot
         | None -> ()))
    wm.windows
;;

let target_box (window : window) (output : output) : Layout.box =
  let output_box = output_box output in
  if window.maximized
  then output_box
  else (
    let base = Layout.spots ~output:output_box ~config:(layout_of output) window.spot in
    match window.spot, window.max_v, window.max_h with
    | Layout.Spot2, true, _ -> { base with h = output_box.y + output_box.h - base.y }
    | Layout.Spot3, _, true -> { base with x = output_box.x; w = output_box.w }
    | _ -> base)
;;

let clamp32 v min_v max_v =
  let v = if min_v > 0l then Int32.max v min_v else v in
  let v = if max_v > 0l then Int32.min v max_v else v in
  Int32.max v 1l
;;

let propose (window : window) width height =
  let width = clamp32 width window.hint_min_w window.hint_max_w in
  let height = clamp32 height window.hint_min_h window.hint_max_h in
  if window.proposed <> (width, height)
  then (
    window.proposed <- width, height;
    River_window.propose_dimensions window.proxy ~width ~height)
;;

let apply_manage_window (window : window) =
  if not window.ssd
  then (
    window.ssd <- true;
    River_window.use_ssd window.proxy);
  if not window.caps_set
  then (
    window.caps_set <- true;
    River_window.set_capabilities
      window.proxy
      ~caps:(caps_or Caps.fullscreen Caps.maximize));
  let edges = if is_dialog window then Edges.none else edges_all in
  if window.tiled_edges <> Some edges
  then (
    window.tiled_edges <- Some edges;
    River_window.set_tiled window.proxy ~edges);
  if window.want_fullscreen <> window.fullscreen
  then
    if window.want_fullscreen
    then (
      let output =
        match window.output with
        | Some o -> o
        | None ->
          (match live_outputs () with
           | o :: _ -> o
           | [] -> failwith "fullscreen without output")
      in
      window.output <- Some output;
      River_window.fullscreen window.proxy ~output:output.proxy;
      window.fullscreen <- true)
    else (
      River_window.exit_fullscreen window.proxy;
      window.fullscreen <- false;
      window.proposed <- -1l, -1l);
  if window.told_fullscreen <> window.fullscreen
  then (
    window.told_fullscreen <- window.fullscreen;
    if window.fullscreen
    then River_window.inform_fullscreen window.proxy
    else River_window.inform_not_fullscreen window.proxy);
  if window.told_maximized <> window.maximized
  then (
    window.told_maximized <- window.maximized;
    if window.maximized
    then River_window.inform_maximized window.proxy
    else River_window.inform_unmaximized window.proxy);
  match window.output with
  | None -> if not window.have_natural then propose window 0l 0l
  | Some output ->
    if window.fullscreen || is_dialog window
    then (if not window.have_natural then propose window 0l 0l)
    else (
      let box = target_box window output in
      propose window (i32 box.w) (i32 box.h);
      River_window.set_dimension_bounds
        window.proxy
        ~max_width:(i32 box.w)
        ~max_height:(i32 box.h))
;;

let remember_natural (window : window) =
  if (not window.have_natural) && window.width > 0l && window.height > 0l
  then (
    window.have_natural <- true;
    window.natural_w <- window.width;
    window.natural_h <- window.height)
;;

let place_unassigned () =
  List.iter
    (fun (window : window) ->
       if (not window.placed) && (not (is_dialog window)) && window.have_natural
       then place_new window)
    wm.windows
;;

let raise_window (window : window) =
  match window.output with
  | Some output when not (is_dialog window) -> push_top output window.spot window
  | _ -> ()
;;

let cycle (window : window) =
  match window.output with
  | None -> ()
  | Some output ->
    let i = spot_index window.spot in
    (match output.stacks.(i) with
     | top :: next :: rest ->
       output.stacks.(i) <- (next :: rest) @ [ top ];
       focus next ~warp:true
     | _ -> ())
;;

let flip_top (window : window) =
  match window.output with
  | None -> ()
  | Some output ->
    let i = spot_index window.spot in
    (match output.stacks.(i) with
     | a :: b :: rest ->
       output.stacks.(i) <- b :: a :: rest;
       focus b ~warp:true
     | _ -> ())
;;

let raise_nth (window : window) n =
  match window.output with
  | None -> ()
  | Some output ->
    let i = spot_index window.spot in
    let stack = output.stacks.(i) in
    (match List.nth_opt stack n with
     | None -> ()
     | Some chosen ->
       output.stacks.(i) <- chosen :: List.filter (fun w -> w != chosen) stack;
       focus chosen ~warp:true)
;;

let move_to_spot (window : window) spot =
  match window.output with
  | None -> ()
  | Some output ->
    push_top output spot window;
    window.proposed <- -1l, -1l;
    focus window ~warp:true
;;

let move_to_output (window : window) (output : output) =
  push_top output window.spot window;
  window.proposed <- -1l, -1l;
  focus window ~warp:true
;;

let output_step delta =
  let outputs = live_outputs () in
  match outputs with
  | [] -> None
  | _ ->
    let n = List.length outputs in
    let cur =
      match wm.current_output with
      | Some o -> output_index o
      | None -> 0
    in
    let i = (cur + delta + (n * 8)) mod n in
    List.nth_opt outputs i
;;

let do_command sw mgr (window : window option) = function
  | Launch argv -> spawn sw mgr argv
  | Exit -> River_window_manager.exit_session (Option.get wm.wm_proxy)
  | Menu ->
    (match window with
     | None -> ()
     | Some w ->
       (match w.output with
        | None -> ()
        | Some output ->
          wm.menu_windows <- output.stacks.(spot_index w.spot);
          if wm.menu_windows != [] then read_menu sw mgr))
  | Close -> Option.iter (fun (w : window) -> River_window.close w.proxy) window
  | Fullscreen ->
    Option.iter (fun (w : window) -> w.want_fullscreen <- not w.want_fullscreen) window
  | Maximize ->
    Option.iter
      (fun (w : window) ->
         w.maximized <- not w.maximized;
         w.proposed <- -1l, -1l)
      window
  | Max_vert ->
    Option.iter
      (fun (w : window) ->
         w.max_v <- not w.max_v;
         w.proposed <- -1l, -1l)
      window
  | Max_horz ->
    Option.iter
      (fun (w : window) ->
         w.max_h <- not w.max_h;
         w.proposed <- -1l, -1l)
      window
  | Toggle_above -> Option.iter (fun (w : window) -> w.above <- not w.above) window
  | Flip_top -> Option.iter flip_top window
  | Cycle -> Option.iter cycle window
  | Raise_nth n -> Option.iter (fun w -> raise_nth w n) window
  | Focus_dir dir ->
    (match wm.current_output with
     | None -> ()
     | Some output ->
       let spot =
         Layout.choose_by_direction
           ~output_w:(to_int output.w)
           ~output_h:(to_int output.h)
           ~align:(layout_of output).spot1_align
           ~spot:wm.current_spot
           ~dir
       in
       focus_top output spot ~warp:true)
  | Move_dir dir ->
    Option.iter
      (fun (w : window) ->
         match w.output with
         | None -> ()
         | Some output ->
           let spot =
             Layout.choose_by_direction
               ~output_w:(to_int output.w)
               ~output_h:(to_int output.h)
               ~align:(layout_of output).spot1_align
               ~spot:w.spot
               ~dir
           in
           move_to_spot w spot)
      window
  | Focus_output delta ->
    (match output_step delta with
     | None -> ()
     | Some output -> focus_output output ~warp:true)
  | Move_output delta ->
    (match window, output_step delta with
     | Some w, Some output -> move_to_output w output
     | _ -> ())
;;

let apply_clicks () =
  List.iter
    (fun (seat : seat) ->
       match seat.pending_focus with
       | None -> ()
       | Some window ->
         seat.pending_focus <- None;
         if not window.closed
         then (
           raise_window window;
           focus window ~warp:false))
    wm.seats
;;

let fallback_focus () =
  match wm.focused with
  | Some w when not w.closed -> ()
  | _ ->
    (match wm.current_output with
     | None -> ()
     | Some output -> focus_output output ~warp:false)
;;

let maybe_warp (seat : seat) =
  if not seat.warp
  then ()
  else (
    seat.warp <- false;
    match wm.current_output with
    | None -> ()
    | Some output ->
      let box =
        Layout.spots
          ~output:(output_box output)
          ~config:(layout_of output)
          wm.current_spot
      in
      let inside =
        seat.have_pointer
        && Layout.contains box (to_int seat.pointer_x) (to_int seat.pointer_y)
      in
      if not inside
      then (
        let x, y = Layout.warp_target box in
        River_seat.pointer_warp seat.proxy ~x:(i32 x) ~y:(i32 y)))
;;

let floating (window : window) = is_dialog window

let pointer_move (seat : seat) (window : window) =
  River_seat.op_start_pointer seat.proxy;
  seat.op <- Move { window; start_x = window.x; start_y = window.y };
  seat.op_delta <- 0l, 0l
;;

let pointer_resize (seat : seat) (window : window) edges =
  River_seat.op_start_pointer seat.proxy;
  River_window.inform_resize_start window.proxy;
  seat.op
  <- Resize
       { window
       ; start_x = window.x
       ; start_y = window.y
       ; start_width = window.width
       ; start_height = window.height
       ; edges
       };
  seat.op_delta <- 0l, 0l
;;

let do_op (seat : seat) =
  match seat.op with
  | NoOp | Move _ -> ()
  | Resize { window; start_width; start_height; edges; _ } ->
    let dx, dy = seat.op_delta in
    let open Int32 in
    let width =
      if Edges.to_int32 edges |> logand (Edges.to_int32 Edges.left) > 0l
      then sub start_width dx
      else start_width
    in
    let width =
      if Edges.to_int32 edges |> logand (Edges.to_int32 Edges.right) > 0l
      then add width dx
      else width
    in
    let height =
      if Edges.to_int32 edges |> logand (Edges.to_int32 Edges.top) > 0l
      then sub start_height dy
      else start_height
    in
    let height =
      if Edges.to_int32 edges |> logand (Edges.to_int32 Edges.bottom) > 0l
      then add height dy
      else height
    in
    propose window (max width 1l) (max height 1l)
;;

let op_end (seat : seat) =
  (match seat.op with
   | Resize { window; _ } -> River_window.inform_resize_end window.proxy
   | _ -> ());
  River_seat.op_end seat.proxy;
  seat.op_release <- false;
  seat.op <- NoOp
;;

let manage_float_ops () =
  List.iter
    (fun (window : window) ->
       if floating window
       then (
         Option.iter
           (fun seat ->
              if seat.op = NoOp then pointer_move seat window;
              window.pointer_move_requested <- None)
           window.pointer_move_requested;
         Option.iter
           (fun seat ->
              if seat.op = NoOp
              then pointer_resize seat window window.pointer_resize_edges;
              window.pointer_resize_requested <- None)
           window.pointer_resize_requested)
       else (
         window.pointer_move_requested <- None;
         window.pointer_resize_requested <- None))
    wm.windows
;;

let manage sw mgr =
  destroy_outputs ();
  destroy_windows ();
  destroy_seats ();
  init_seats wm.seats;
  ensure_current_output ();
  retile_parented ();
  List.iter remember_natural wm.windows;
  place_unassigned ();
  apply_clicks ();
  let commands =
    List.concat_map
      (fun (seat : seat) ->
         let cmds = seat.commands in
         seat.commands <- [];
         cmds)
      wm.seats
  in
  List.iter (fun cmd -> do_command sw mgr wm.focused cmd) commands;
  fallback_focus ();
  manage_float_ops ();
  List.iter
    (fun (seat : seat) -> if seat.op_release then op_end seat else do_op seat)
    wm.seats;
  List.iter apply_manage_window wm.windows;
  (match wm.focused with
   | Some window when not window.closed ->
     List.iter
       (fun (seat : seat) -> River_seat.focus_window seat.proxy ~window:window.proxy)
       wm.seats
   | _ -> List.iter (fun (seat : seat) -> River_seat.clear_focus seat.proxy) wm.seats);
  List.iter maybe_warp wm.seats
;;

let shown (window : window) =
  if window.closed
  then false
  else if is_dialog window
  then (
    match window.parent with
    | None -> true
    | Some parent ->
      (match parent.output with
       | None -> false
       | Some output ->
         option_is parent (top_of output parent.spot)
         || parent.maximized
         || parent.fullscreen))
  else (
    match window.output with
    | None -> false
    | Some output ->
      option_is window (top_of output window.spot)
      || window.maximized
      || window.fullscreen)
;;

let position_of (window : window) =
  match window.output with
  | None -> window.x, window.y
  | Some output ->
    if window.fullscreen
    then output.x, output.y
    else if is_dialog window
    then (
      let px, py, pw, ph =
        match window.parent with
        | Some p -> p.x, p.y, p.width, p.height
        | None -> output.x, output.y, output.w, output.h
      in
      let x = Int32.add px (Int32.div (Int32.sub pw window.width) 2l) in
      let y = Int32.add py (Int32.div (Int32.sub ph window.height) 2l) in
      let max_x = Int32.sub (Int32.add output.x output.w) window.width in
      let max_y = Int32.sub (Int32.add output.y output.h) window.height in
      Int32.max output.x (Int32.min x max_x), Int32.max output.y (Int32.min y max_y))
    else (
      let box = target_box window output in
      let slack_w = Int32.sub (i32 box.w) window.width in
      let slack_h = Int32.sub (i32 box.h) window.height in
      let x = Int32.add (i32 box.x) (if slack_w > 0l then Int32.div slack_w 2l else 0l) in
      let y = Int32.add (i32 box.y) (if slack_h > 0l then Int32.div slack_h 2l else 0l) in
      let max_x = Int32.sub (Int32.add output.x output.w) window.width in
      let max_y = Int32.sub (Int32.add output.y output.h) window.height in
      Int32.max output.x (Int32.min x max_x), Int32.max output.y (Int32.min y max_y))
;;

let set_position (window : window) x y =
  if window.fullscreen
  then ()
  else (
    River_node.set_position window.node ~x ~y;
    window.x <- x;
    window.y <- y)
;;

let paint_border (window : window) =
  if window.fullscreen
  then ()
  else (
    let r, g, b, a =
      if option_is window wm.focused then Config.border_focus else Config.border_blur
    in
    River_window.set_borders
      window.proxy
      ~edges:edges_all
      ~width:Config.border_width
      ~r
      ~g
      ~b
      ~a)
;;

let restack () =
  let shown_windows = List.filter shown wm.windows in
  let tiled = List.filter (fun w -> (not (is_dialog w)) && not w.above) shown_windows in
  let dialogs = List.filter is_dialog shown_windows in
  let above =
    List.filter (fun (w : window) -> w.above && not (is_dialog w)) shown_windows
  in
  List.iter (fun (w : window) -> River_node.place_top w.node) (List.rev tiled);
  (match wm.focused with
   | Some w when (not (is_dialog w)) && not w.above -> River_node.place_top w.node
   | _ -> ());
  List.iter
    (fun (w : window) ->
       match w.parent with
       | Some parent -> River_node.place_above w.node ~other:parent.node
       | None -> River_node.place_top w.node)
    dialogs;
  List.iter (fun (w : window) -> River_node.place_top w.node) above;
  match wm.focused with
  | Some w when w.fullscreen -> River_node.place_top w.node
  | _ -> ()
;;

let seat_holds (window : window) =
  List.exists
    (fun (seat : seat) ->
       match seat.op with
       | Move { window = w; _ } | Resize { window = w; _ } -> w == window
       | NoOp -> false)
    wm.seats
;;

let render () =
  List.iter
    (fun (seat : seat) ->
       match seat.op with
       | Move { window; start_x; start_y } ->
         let dx, dy = seat.op_delta in
         set_position window (Int32.add start_x dx) (Int32.add start_y dy)
       | Resize { window; start_x; start_y; start_width; start_height; edges } ->
         let x =
           if Int32.logand (Edges.to_int32 edges) (Edges.to_int32 Edges.left) > 0l
           then Int32.sub (Int32.add start_x start_width) window.width
           else start_x
         in
         let y =
           if Int32.logand (Edges.to_int32 edges) (Edges.to_int32 Edges.top) > 0l
           then Int32.sub (Int32.add start_y start_height) window.height
           else start_y
         in
         set_position window x y
       | NoOp -> ())
    wm.seats;
  List.iter
    (fun (window : window) ->
       if seat_holds window
       then ()
       else (
         let x, y = position_of window in
         set_position window x y);
       paint_border window;
       if shown window
       then River_window.show window.proxy
       else River_window.hide window.proxy)
    wm.windows;
  restack ()
;;

let find_window proxy =
  let id = Wayland.Proxy.id proxy in
  List.find_opt (fun (w : window) -> Int32.equal (Wayland.Proxy.id w.proxy) id) wm.windows
;;

let output_listener (output : output) =
  object
    inherit [_] River_output.v4
    method user_data = My_user_data (Output output)
    method bind_version = `V4

    method on_removed data =
      let (Output output) = user_data data in
      output.removed <- true

    method on_wl_output _ ~name:_ = ()

    method on_position data ~x ~y =
      let (Output output) = user_data data in
      output.x <- x;
      output.y <- y

    method on_dimensions data ~width ~height =
      let (Output output) = user_data data in
      if output.w <> width || output.h <> height
      then (
        output.w <- width;
        output.h <- height;
        Array.iter (List.iter (fun (w : window) -> w.proposed <- -1l, -1l)) output.stacks)
  end
;;

let seat_listener (seat : seat) =
  object
    inherit [_] River_seat.v4
    method user_data = My_user_data (Seat seat)
    method bind_version = `V4

    method on_window_interaction data ~window =
      let (Seat seat) = user_data data in
      let (Window window) = user_data window in
      seat.pending_focus <- Some window

    method on_removed data =
      let (Seat seat) = user_data data in
      seat.removed <- true

    method on_pointer_leave _ = ()
    method on_pointer_enter _ ~window:_ = ()

    method on_op_release data =
      let (Seat seat) = user_data data in
      seat.op_release <- true

    method on_op_delta data ~dx ~dy =
      let (Seat seat) = user_data data in
      seat.op_delta <- dx, dy

    method on_wl_seat _ ~name:_ = ()

    method on_pointer_position data ~x ~y =
      let (Seat seat) = user_data data in
      seat.pointer_x <- x;
      seat.pointer_y <- y;
      seat.have_pointer <- true

    method on_shell_surface_interaction _ ~shell_surface:_ = ()
  end
;;

let window_listener (window : window) =
  object
    inherit [_] River_window.v4
    method bind_version = `V4
    method user_data = My_user_data (Window window)

    method on_pointer_resize_requested data ~seat ~edges =
      let (Window window) = user_data data in
      let (Seat seat) = user_data seat in
      window.pointer_resize_requested <- Some seat;
      window.pointer_resize_edges <- edges

    method on_pointer_move_requested data ~seat =
      let (Window window) = user_data data in
      let (Seat seat) = user_data seat in
      window.pointer_move_requested <- Some seat

    method on_dimensions data ~width ~height =
      let (Window window) = user_data data in
      window.width <- width;
      window.height <- height;
      if (not window.have_natural) || not window.placed then wm.needs_manage <- true

    method on_closed data =
      let (Window window) = user_data data in
      window.closed <- true

    method on_title data ~title =
      let (Window window) = user_data data in
      window.title <- title

    method on_app_id data ~app_id =
      let (Window window) = user_data data in
      window.app_id <- app_id

    method on_parent data ~parent =
      let (Window window) = user_data data in
      window.parent
      <- (match parent with
          | None -> None
          | Some proxy -> find_window proxy);
      window.placed <- false;
      window.proposed <- -1l, -1l

    method on_dimensions_hint data ~min_width ~min_height ~max_width ~max_height =
      let (Window window) = user_data data in
      window.hint_min_w <- min_width;
      window.hint_min_h <- min_height;
      window.hint_max_w <- max_width;
      window.hint_max_h <- max_height;
      window.proposed <- -1l, -1l

    method on_fullscreen_requested data ~output:_ =
      let (Window window) = user_data data in
      window.want_fullscreen <- true

    method on_exit_fullscreen_requested data =
      let (Window window) = user_data data in
      window.want_fullscreen <- false

    method on_maximize_requested data =
      let (Window window) = user_data data in
      window.maximized <- true;
      window.proposed <- -1l, -1l

    method on_unmaximize_requested data =
      let (Window window) = user_data data in
      window.maximized <- false;
      window.proposed <- -1l, -1l

    method on_unreliable_pid _ ~unreliable_pid:_ = ()
    method on_show_window_menu_requested _ ~x:_ ~y:_ = ()
    method on_presentation_hint _ ~hint:_ = ()
    method on_decoration_hint _ ~hint:_ = ()
    method on_minimize_requested _ = ()
    method on_identifier _ ~identifier:_ = ()
  end
;;

let window_manager_listener sw mgr =
  object
    inherit [_] River_window_manager.v4

    method on_unavailable _ =
      prerr_endline "woat: another window manager is already running";
      exit 1

    method on_window _ proxy =
      let window : window =
        { proxy
        ; node = River_window.get_node proxy (new River_node.v4)
        ; x = 0l
        ; y = 0l
        ; width = 0l
        ; height = 0l
        ; hint_min_w = 0l
        ; hint_min_h = 0l
        ; hint_max_w = 0l
        ; hint_max_h = 0l
        ; title = None
        ; app_id = None
        ; parent = None
        ; spot = Layout.Spot1
        ; output = None
        ; natural_w = 0l
        ; natural_h = 0l
        ; have_natural = false
        ; placed = false
        ; proposed = -1l, -1l
        ; closed = false
        ; fullscreen = false
        ; want_fullscreen = false
        ; maximized = false
        ; max_v = false
        ; max_h = false
        ; above = false
        ; ssd = false
        ; caps_set = false
        ; tiled_edges = None
        ; told_fullscreen = false
        ; told_maximized = false
        ; pointer_move_requested = None
        ; pointer_resize_requested = None
        ; pointer_resize_edges = Edges.none
        }
      in
      Wayland.Proxy.Handler.attach proxy (window_listener window);
      wm.windows <- window :: wm.windows

    method on_seat _ proxy =
      let seat : seat =
        { proxy
        ; init = true
        ; removed = false
        ; pointer_x = 0l
        ; pointer_y = 0l
        ; have_pointer = false
        ; pending_focus = None
        ; warp = false
        ; commands = []
        ; op = NoOp
        ; op_delta = 0l, 0l
        ; op_release = false
        ; bindings = []
        }
      in
      Wayland.Proxy.Handler.attach proxy (seat_listener seat);
      wm.seats <- seat :: wm.seats

    method on_output _ proxy =
      let output : output =
        { proxy
        ; removed = false
        ; x = 0l
        ; y = 0l
        ; w = 0l
        ; h = 0l
        ; stacks = [| []; []; [] |]
        }
      in
      Wayland.Proxy.Handler.attach proxy (output_listener output);
      wm.outputs <- output :: wm.outputs

    method on_render_start proxy =
      render ();
      if wm.needs_manage
      then (
        wm.needs_manage <- false;
        River_window_manager.manage_dirty proxy);
      River_window_manager.render_finish proxy

    method on_manage_start proxy =
      manage sw mgr;
      River_window_manager.manage_finish proxy

    method on_finished _ = exit 0
    method on_session_unlocked _ = ()
    method on_session_locked _ = ()
  end
;;

let main ~net ~mgr =
  Eio.Switch.run
  @@ fun sw ->
  let transport = Wayland.Unix_transport.connect ~sw ~net () in
  let display = Wayland.Client.connect ~sw transport in
  let registry = Wayland.Registry.of_display display in
  let river_window_wm = Wayland.Registry.bind registry (window_manager_listener sw mgr) in
  let river_xkb_bindings = Wayland.Registry.bind registry (new River_xkb_bindings.v2) in
  wm.wm_proxy <- Some river_window_wm;
  wm.xkb_proxy <- Some river_xkb_bindings
;;

let () = Eio_main.run @@ fun env -> main ~net:env#net ~mgr:env#process_mgr
