(* SPDX-FileCopyrightText: © 2026 Xaver Hellauer <xaver@hellauer.bayern> *)
(* SPDX-FileCopyrightText: © 2026 Grok <grok@x.ai> *)
(* SPDX-License-Identifier: 0BSD *)

(* Pure geometry for woat's three static spots.
   Ported from seanpringle/xoat setup.c and spot.c. The numbers are the
   same, including the portrait rotation and the 10..90 percent clamp. *)

type spot =
  | Spot1
  | Spot2
  | Spot3

module Align = struct
  type t =
    | Left
    | Right
end

type dir =
  | Left
  | Right
  | Up
  | Down

type box =
  { x : int
  ; y : int
  ; w : int
  ; h : int
  }

type config =
  { spot1_align : Align.t
  ; spot1_width_pct : int
  ; spot2_height_pct : int
  }

let gap = 1
let clamp_pct pct = min 90 (max 10 pct)
let pct_of total pct = int_of_float (float total /. 100. *. float (clamp_pct pct))

let spots ~(output : box) ~(config : config) : spot -> box =
  let x = output.x
  and y = output.y
  and w = output.w
  and h = output.h in
  if w < h
  then (
    (* Portrait: the wide layout is rotated so spot 1 stays the large tile. *)
    let height_spot1 = pct_of h config.spot1_width_pct in
    let width_spot2 = pct_of w config.spot2_height_pct in
    let spot1 =
      { x
      ; y =
          (match config.spot1_align with
           | Align.Left -> y
           | Align.Right -> y + h - height_spot1)
      ; w
      ; h = height_spot1
      }
    in
    let band_y =
      match config.spot1_align with
      | Align.Left -> y + height_spot1 + gap
      | Align.Right -> y
    in
    let band_h = h - height_spot1 - gap in
    let band_w = w - width_spot2 - gap in
    let spot3 = { x; y = band_y; w = band_w; h = band_h } in
    let spot2 = { x = x + w - width_spot2; y = band_y; w = width_spot2; h = band_h } in
    function
    | Spot1 -> spot1
    | Spot2 -> spot2
    | Spot3 -> spot3)
  else (
    let width_spot1 = pct_of w config.spot1_width_pct in
    let height_spot2 = pct_of h config.spot2_height_pct in
    let spot1 =
      { x =
          (match config.spot1_align with
           | Align.Left -> x
           | Align.Right -> x + w - width_spot1)
      ; y
      ; w = width_spot1
      ; h
      }
    in
    let col_x =
      match config.spot1_align with
      | Align.Left -> x + width_spot1 + gap
      | Align.Right -> x
    in
    let col_w = w - width_spot1 - gap in
    let spot2 = { x = col_x; y; w = col_w; h = height_spot2 } in
    let spot3 =
      { x = col_x; y = y + height_spot2 + gap; w = col_w; h = h - height_spot2 - gap }
    in
    function
    | Spot1 -> spot1
    | Spot2 -> spot2
    | Spot3 -> spot3)
;;

let choose_by_direction ~output_w ~output_h ~align ~spot:_ ~dir =
  if output_w < output_h
  then (
    match dir with
    | Left -> Spot3
    | Right -> Spot2
    | Up ->
      (match align with
       | Align.Left -> Spot1
       | Align.Right -> Spot2)
    | Down ->
      (match align with
       | Align.Left -> Spot2
       | Align.Right -> Spot1))
  else (
    match dir with
    | Up -> Spot2
    | Down -> Spot3
    | Left ->
      (match align with
       | Align.Left -> Spot1
       | Align.Right -> Spot2)
    | Right ->
      (match align with
       | Align.Left -> Spot2
       | Align.Right -> Spot1))
;;

let smart_spot ~output ~config ~width ~height =
  (* Smallest fitting spot, searched from spot 3 back to spot 1.
     If nothing fits, spot 1. *)
  let fits spot =
    let b = spots ~output ~config spot in
    width <= b.w && height <= b.h
  in
  if fits Spot3 then Spot3 else if fits Spot2 then Spot2 else Spot1
;;

let contains box px py =
  px >= box.x && py >= box.y && px < box.x + box.w && py < box.y + box.h
;;

let warp_target box = box.x + box.w - 10, box.y + 10

let overlap a_origin a_span b_origin b_span =
  min (a_origin + a_span) (b_origin + b_span) - max a_origin b_origin > 0
;;

let choose_output_by_direction ~outputs ~current ~dir =
  (* [outputs] is an index * box list. Mirrors xoat monitor.c: prefer an
     output on the same row or column, otherwise the nearest beyond. *)
  let select ~on_axis ~beyond ~closer =
    let on_line = List.filter (fun (_i, box) -> on_axis box && beyond box) outputs in
    let pool =
      match on_line with
      | [] -> List.filter (fun (_i, box) -> beyond box) outputs
      | xs -> xs
    in
    match pool with
    | [] -> None
    | (i0, b0) :: rest ->
      let i, _ =
        List.fold_left
          (fun (bi, bb) (i, b) -> if closer b bb then i, b else bi, bb)
          (i0, b0)
          rest
      in
      Some i
  in
  match dir with
  | Left ->
    select
      ~on_axis:(fun b -> overlap b.y b.h current.y current.h)
      ~beyond:(fun b -> b.x < current.x)
      ~closer:(fun b bb -> b.x >= bb.x)
  | Right ->
    select
      ~on_axis:(fun b -> overlap b.y b.h current.y current.h)
      ~beyond:(fun b -> b.x >= current.x + current.w)
      ~closer:(fun b bb -> b.x <= bb.x)
  | Up ->
    select
      ~on_axis:(fun b -> overlap b.x b.w current.x current.w)
      ~beyond:(fun b -> b.y < current.y)
      ~closer:(fun b bb -> b.y >= bb.y)
  | Down ->
    select
      ~on_axis:(fun b -> overlap b.x b.w current.x current.w)
      ~beyond:(fun b -> b.y >= current.y + current.h)
      ~closer:(fun b bb -> b.y <= bb.y)
;;
