(* SPDX-FileCopyrightText: © 2026 Ricardo Mapurunga Junior *)
(* SPDX-License-Identifier: 0BSD *)

open Eio.Std
open Wayland.Wayland_client
open River
open Xkbcommon
module River_window_manager = River_window_management_v1_client.River_window_manager_v1
module River_window = River_window_management_v1_client.River_window_v1
module River_xkb_bindings = River_xkb_bindings_v1_client.River_xkb_bindings_v1
module River_xkb_binding = River_xkb_bindings_v1_client.River_xkb_binding_v1
module River_seat = River_window_management_v1_client.River_seat_v1
module River_output = River_window_management_v1_client.River_output_v1
module River_node = River_window_management_v1_client.River_node_v1
module River_pointer_binding = River_window_management_v1_client.River_pointer_binding_v1
module Edges = River_window_management_v1_client.River_window_v1.Edges

type action =
  | NoAction
  | SpawnFoot
  | Close
  | FocusNext
  | Move
  | Resize
  | Exit

type window =
  { proxy : [ `V4 ] River_window.t
  ; node : [ `V4 ] River_node.t
  ; mutable x : int32
  ; mutable y : int32
  ; mutable width : int32
  ; mutable height : int32
  ; mutable init : bool
  ; mutable closed : bool
  ; mutable pointer_move_requested : seat option
  ; mutable pointer_resize_requested : seat option
  ; mutable pointer_resize_requested_edges : Edges.t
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

and xkb_binding =
  { proxy : [ `V2 ] River_xkb_binding.t
  ; seat : seat
  ; action : action
  }

and pointer_binding =
  { proxy : [ `V4 ] River_pointer_binding.t
  ; seat : seat
  ; action : action
  }

and seat =
  { proxy : [ `V4 ] River_seat.t
  ; mutable init : bool
  ; mutable removed : bool
  ; mutable focused : window option
  ; mutable hovered : window option
  ; mutable interacted : window option
  ; mutable op : seat_op
  ; mutable op_delta : int32 * int32
  ; mutable op_release : bool
  ; mutable pending_action : action
  ; mutable bindings : xkb_binding list
  ; mutable pointer_bindings : pointer_binding list
  }

type output =
  { proxy : [ `V4 ] River_output.t
  ; mutable removed : bool
  }

type window_manager =
  { mutable wm_proxy : [ `V4 ] River_window_manager.t option
  ; mutable xkb_proxy : [ `V2 ] River_xkb_bindings.t option
  ; mutable outputs : output list
  ; mutable windows : window list
  ; mutable seats : seat list
  }

type 'a my_user_data =
  | Window : window -> [ `River_window_v1 ] my_user_data
  | Output : output -> [ `River_output_v1 ] my_user_data
  | Seat : seat -> [ `River_seat_v1 ] my_user_data
  | XkbBinding : seat * action -> [ `River_xkb_binding_v1 ] my_user_data
  | PointerBinding : seat * action -> [ `River_pointer_binding_v1 ] my_user_data
  | WindowManager : window_manager -> [ `River_window_manager_v1 ] my_user_data

type ('a, 'role) Wayland.S.user_data +=
  | My_user_data : 'a my_user_data -> ('a, [ `Client ]) Wayland.S.user_data

let user_data (proxy : ('a, _, 'role) Wayland.Proxy.t) : 'a my_user_data =
  match Wayland.Proxy.user_data proxy with
  | My_user_data x -> x
  | Wayland.S.No_data -> Fmt.failwith "No data attached to %a!" Wayland.Proxy.pp proxy
  | _ -> Fmt.failwith "Unexpected data attached to %a!" Wayland.Proxy.pp proxy
;;

let wm : window_manager =
  { wm_proxy = None; xkb_proxy = None; outputs = []; windows = []; seats = [] }
;;

let set_position (window : window) (x : int32) (y : int32) =
  River_node.set_position window.node ~x ~y;
  window.x <- x;
  window.y <- y
;;

let destroy_outputs () =
  let removed, rest = List.partition (fun o -> o.removed) wm.outputs in
  wm.outputs <- rest;
  List.iter
    (fun output ->
       River_output.destroy output.proxy;
       Wayland.Proxy.delete output.proxy)
    removed
;;

let destroy_windows () =
  let removed, rest = List.partition (fun w -> w.closed) wm.windows in
  wm.windows <- rest;
  List.iter
    (fun window ->
       List.iter
         (fun (seat : seat) ->
            (match seat.focused with
             | Some focused when focused == window -> seat.focused <- None
             | _ -> ());
            match seat.op with
            | (Resize { window = w; _ } | Move { window = w; _ }) when w == window ->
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
       List.iter
         (fun (b : pointer_binding) -> River_pointer_binding.destroy b.proxy)
         seat.pointer_bindings;
       River_seat.destroy seat.proxy;
       Wayland.Proxy.delete seat.proxy)
    removed;
  wm.seats <- rest
;;

let xkb_binding_listener seat action =
  object
    inherit [_] River_xkb_binding.v2

    method on_pressed data =
      let (XkbBinding (seat, action)) = user_data data in
      seat.pending_action <- action

    method user_data = My_user_data (XkbBinding (seat, action))
    method bind_version = `V2
    method on_stop_repeat id = ()
    method on_released id = ()
  end
;;

let pointer_binding_listener seat action =
  object
    inherit [_] River_pointer_binding.v4
    method user_data = My_user_data (PointerBinding (seat, action))

    method on_pressed data =
      let (PointerBinding (seat, action)) = user_data data in
      seat.pending_action <- action

    method on_released data = ()
  end
;;

let create_xkb_binding xkb_bindings (seat : seat) modifiers keysym action =
  let proxy =
    River_xkb_bindings.get_xkb_binding
      xkb_bindings
      (xkb_binding_listener seat action)
      ~seat:seat.proxy
      ~keysym
      ~modifiers
  in
  River_xkb_binding.enable proxy;
  { proxy; seat; action }
;;

let create_pointer_binding seat button modifiers action : pointer_binding =
  let listener = pointer_binding_listener seat action in
  let proxy = River_seat.get_pointer_binding seat.proxy listener ~button ~modifiers in
  River_pointer_binding.enable proxy;
  { proxy; seat; action }
;;

let init_windows windows =
  List.filter (fun window -> window.init) windows
  |> List.iter (fun window ->
    window.init <- false;
    River_node.set_position window.node ~x:0l ~y:0l;
    River_window.propose_dimensions window.proxy ~width:0l ~height:0l)
;;

let init_seats seats =
  let open Xkbcommon.Keysym in
  let super = River_seat.Modifiers.mod4 in
  let xkb_proxy = Option.get wm.xkb_proxy in
  let key_to_i32 k = Int32.of_int (to_int k) in
  List.filter (fun (s : seat) -> s.init) seats
  |> List.iter (fun (seat : seat) ->
    seat.init <- false;
    let bindings =
      [ create_xkb_binding xkb_proxy seat super (key_to_i32 K_space) SpawnFoot
      ; create_xkb_binding xkb_proxy seat super (key_to_i32 K_q) Close
      ; create_xkb_binding xkb_proxy seat super (key_to_i32 K_n) FocusNext
      ; create_xkb_binding xkb_proxy seat super (key_to_i32 K_Escape) Exit
      ]
    in
    let pointer_bindings =
      [ create_pointer_binding seat 0x110l super Move
      ; create_pointer_binding seat 0x111l super Resize
      ]
    in
    seat.bindings <- bindings;
    seat.pointer_bindings <- pointer_bindings)
;;

let focus_top (seat : seat) =
  match wm.windows with
  | [] ->
    River_seat.clear_focus seat.proxy;
    seat.focused <- None
  | w :: ws ->
    River_seat.focus_window seat.proxy ~window:w.proxy;
    River_node.place_top w.node;
    seat.focused <- Some w
;;

let contains_edge edges edge =
  Int32.logand (Edges.to_int32 edges) (Edges.to_int32 edge) > 0l
;;

let render () =
  List.iter
    (fun (seat : seat) ->
       let open Int32 in
       let dx, dy = seat.op_delta in
       match seat.op with
       | NoOp -> ()
       | Move { window; start_x; start_y } ->
         set_position window (add start_x dx) (add start_y dy)
       | Resize { window; start_x; start_y; start_width; start_height; edges } ->
         let x =
           if contains_edge Edges.left edges
           then sub (add start_x start_width) window.width
           else start_x
         in
         let y =
           if contains_edge Edges.top edges
           then sub (add start_y start_height) window.height
           else start_y
         in
         set_position window x y)
    wm.seats
;;

let pointer_move seat window =
  seat.interacted <- Some window;
  River_seat.op_start_pointer seat.proxy;
  seat.op <- Move { window; start_x = window.x; start_y = window.y };
  seat.op_delta <- 0l, 0l
;;

let pointer_resize seat window edges =
  seat.interacted <- Some window;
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

let edge_union e1 e2 =
  Int32.logor (Edges.to_int32 e1) (Edges.to_int32 e2) |> Edges.of_int32
;;

let do_action sw mgr seat : unit =
  let action = seat.pending_action in
  seat.pending_action <- NoAction;
  match action with
  | NoAction -> ()
  | SpawnFoot -> ignore @@ Eio.Process.spawn ~sw mgr [ "foot" ]
  | Exit -> River_window_manager.exit_session (Option.get wm.wm_proxy)
  | Close -> Option.iter (fun (w : window) -> River_window.close w.proxy) seat.focused
  | Move ->
    (match seat.op, seat.hovered with
     | NoOp, Some window -> pointer_move seat window
     | _ -> ())
  | Resize ->
    (match seat.op, seat.hovered with
     | NoOp, Some window ->
       pointer_resize seat window (edge_union Edges.bottom Edges.right)
     | _ -> ())
  | FocusNext ->
    (match wm.windows with
     | w1 :: w2 :: ws ->
       wm.windows <- (w2 :: ws) @ [ w1 ];
       focus_top seat
     | _ -> ())
;;

let do_op seat =
  let open Int32 in
  match seat.op with
  | NoOp -> ()
  | Move { window; start_x; start_y } -> ()
  | Resize { window; start_x; start_y; start_width; start_height; edges } ->
    let dx, dy = seat.op_delta in
    let width =
      if contains_edge Edges.left edges then sub start_width dx else start_width
    in
    let width = if contains_edge Edges.right edges then add width dx else width in
    let height =
      if contains_edge Edges.top edges then sub start_height dy else start_height
    in
    let height = if contains_edge Edges.bottom edges then add height dy else height in
    River_window.propose_dimensions
      window.proxy
      ~width:(Int32.max width 1l)
      ~height:(Int32.max height 1l)
;;

let manage_windows () =
  List.iter
    (fun window ->
       Option.iter
         (fun seat ->
            pointer_move seat window;
            window.pointer_move_requested <- None)
         window.pointer_move_requested;
       Option.iter
         (fun seat ->
            pointer_resize seat window window.pointer_resize_requested_edges;
            window.pointer_resize_requested <- None)
         window.pointer_resize_requested)
    wm.windows
;;

let move_interacted_to_top seat =
  match seat.interacted with
  | None -> ()
  | Some window ->
    let other_windows =
      List.filter (fun (w : window) -> w.proxy != window.proxy) wm.windows
    in
    wm.windows <- window :: other_windows;
    seat.interacted <- None
;;

let op_end seat =
  (match seat.op with
   | Resize { window; _ } -> River_window.inform_resize_end window.proxy
   | _ -> ());
  River_seat.op_end seat.proxy;
  seat.op_release <- false;
  seat.op <- NoOp
;;

let manage_seats sw mgr =
  List.iter
    (fun seat ->
       move_interacted_to_top seat;
       focus_top seat;
       do_action sw mgr seat;
       if seat.op_release then op_end seat else do_op seat)
    wm.seats
;;

let output_listener output =
  object
    inherit [_] River_output.v4
    method user_data = My_user_data (Output output)

    method on_removed data =
      let (Output output) = user_data data in
      output.removed <- true

    method bind_version = `V4
    method on_wl_output _ ~name:_ = ()
    method on_position _ ~x:_ ~y:_ = ()
    method on_dimensions _ ~width:_ ~height:_ = ()
  end
;;

let seat_listener seat =
  object
    inherit [_] River_seat.v4
    method user_data = My_user_data (Seat seat)
    method bind_version = `V4

    method on_window_interaction data ~window =
      let (Seat seat) = user_data data in
      let (Window window) = user_data window in
      seat.interacted <- Some window

    method on_removed data =
      let (Seat seat) = user_data data in
      seat.removed <- true

    method on_pointer_leave data =
      let (Seat seat) = user_data data in
      seat.hovered <- None

    method on_pointer_enter data ~window =
      let (Seat seat) = user_data data in
      let (Window window) = user_data window in
      seat.hovered <- Some window

    method on_op_release data =
      let (Seat seat) = user_data data in
      seat.op_release <- true

    method on_op_delta data ~dx ~dy =
      let (Seat seat) = user_data data in
      seat.op_delta <- dx, dy

    method on_wl_seat _ ~name:_ = ()
    method on_pointer_position _ ~x:_ ~y:_ = ()
    method on_shell_surface_interaction _ ~shell_surface:_ = ()
  end
;;

let window_listener window =
  object
    inherit [_] River_window.v4
    method bind_version = `V4
    method user_data = My_user_data (Window window)

    method on_pointer_resize_requested data ~seat ~edges =
      let (Window window) = user_data data in
      let (Seat seat) = user_data seat in
      window.pointer_resize_requested <- Some seat;
      window.pointer_resize_requested_edges <- edges

    method on_pointer_move_requested data ~seat =
      let (Window window) = user_data data in
      let (Seat seat) = user_data seat in
      window.pointer_move_requested <- Some seat

    method on_dimensions data ~width ~height =
      let (Window window) = user_data data in
      window.width <- width;
      window.height <- height

    method on_closed data =
      let (Window window) = user_data data in
      window.closed <- true

    method on_unreliable_pid _ ~unreliable_pid:_ = ()
    method on_unmaximize_requested _ = ()
    method on_title _ ~title:_ = ()
    method on_show_window_menu_requested _ ~x:_ ~y:_ = ()
    method on_presentation_hint _ ~hint:_ = ()
    method on_decoration_hint _ ~hint:_ = ()
    method on_app_id _ ~app_id:_ = ()
    method on_parent _ ~parent:_ = ()
    method on_minimize_requested _ = ()
    method on_maximize_requested _ = ()
    method on_identifier _ ~identifier:_ = ()
    method on_fullscreen_requested _ ~output:_ = ()
    method on_exit_fullscreen_requested _ = ()
    method on_dimensions_hint _ ~min_width:_ ~min_height:_ ~max_width:_ ~max_height:_ = ()
  end
;;

let window_manager_listener sw mgr =
  object
    inherit [_] River_window_manager.v4

    method on_unavailable _ =
      Stdlib.print_endline "Error: Another WM is already running";
      Stdlib.exit 1

    method on_window _ proxy =
      let window : window =
        { proxy
        ; node = River_window.get_node proxy (new River_node.v4)
        ; init = true
        ; closed = false
        ; x = 0l
        ; y = 0l
        ; width = 0l
        ; height = 0l
        ; pointer_move_requested = None
        ; pointer_resize_requested = None
        ; pointer_resize_requested_edges = Edges.none
        }
      in
      Wayland.Proxy.Handler.attach proxy (window_listener window);
      wm.windows <- window :: wm.windows

    method on_seat _ proxy =
      let seat : seat =
        { proxy
        ; init = true
        ; removed = false
        ; focused = None
        ; hovered = None
        ; interacted = None
        ; op = NoOp
        ; op_release = false
        ; op_delta = 0l, 0l
        ; pending_action = NoAction
        ; bindings = []
        ; pointer_bindings = []
        }
      in
      Wayland.Proxy.Handler.attach proxy (seat_listener seat);
      wm.seats <- seat :: wm.seats

    method on_output _ proxy =
      let output : output = { proxy; removed = false } in
      Wayland.Proxy.Handler.attach proxy (output_listener output);
      wm.outputs <- output :: wm.outputs

    method on_render_start proxy =
      render ();
      River_window_manager.render_finish proxy

    method on_manage_start proxy =
      destroy_outputs ();
      destroy_windows ();
      destroy_seats ();
      init_windows wm.windows;
      init_seats wm.seats;
      manage_windows ();
      manage_seats sw mgr;
      River_window_manager.manage_finish proxy

    method on_finished _ = Stdlib.exit 0
    method on_session_unlocked _ = ()
    method on_session_locked _ = ()
  end
;;

let main ~net ~mgr =
  let open Wayland in
  Eio.Switch.run
  @@ fun sw ->
  let transport = Unix_transport.connect ~sw ~net () in
  let display = Client.connect ~sw transport in
  let registry = Registry.of_display display in
  let river_window_wm = Registry.bind registry (window_manager_listener sw mgr) in
  let river_xkb_bindings = Registry.bind registry (new River_xkb_bindings.v2) in
  wm.wm_proxy <- Some river_window_wm;
  wm.xkb_proxy <- Some river_xkb_bindings
;;

let () = Eio_main.run @@ fun env -> main ~net:env#net ~mgr:env#process_mgr
