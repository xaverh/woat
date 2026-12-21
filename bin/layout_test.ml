(* SPDX-FileCopyrightText: © 2026 Xaver Hellauer <xaver@hellauer.bayern> *)
(* SPDX-FileCopyrightText: © 2026 Grok <grok@x.ai> *)
(* SPDX-License-Identifier: 0BSD *)

(* Numbers checked against xoat's setup.c for a 1920x1080 output at 60/50
   and the same output turned portrait. *)

open Layout

let box x y w h : box = { x; y; w; h }

let expect name got want =
  if got <> want
  then (
    Printf.eprintf "FAIL %s: got %d want %d\n%!" name got want;
    exit 1)
;;

let () =
  let wide = box 0 0 1920 1080 in
  let config =
    { spot1_align = Align.Left; spot1_width_pct = 60; spot2_height_pct = 50 }
  in
  let s = spots ~output:wide ~config in
  let s1 = s Spot1
  and s2 = s Spot2
  and s3 = s Spot3 in
  expect "s1.w" s1.w 1152;
  expect "s1.h" s1.h 1080;
  expect "s1.x" s1.x 0;
  expect "s2.x" s2.x 1153;
  expect "s2.y" s2.y 0;
  expect "s2.w" s2.w 767;
  expect "s2.h" s2.h 540;
  expect "s3.x" s3.x 1153;
  expect "s3.y" s3.y 541;
  expect "s3.w" s3.w 767;
  expect "s3.h" s3.h 539;
  let right = { config with spot1_align = Align.Right } in
  let r = spots ~output:wide ~config:right in
  let r1 = r Spot1
  and r2 = r Spot2 in
  expect "r1.x" r1.x (1920 - 1152);
  expect "r2.x" r2.x 0;
  let tall = box 0 0 1080 1920 in
  let p = spots ~output:tall ~config in
  let p1 = p Spot1
  and p2 = p Spot2
  and p3 = p Spot3 in
  expect "p1.h" p1.h 1152;
  expect "p1.w" p1.w 1080;
  expect "p3.y" p3.y 1153;
  expect "p3.w" p3.w 539;
  expect "p3.h" p3.h 767;
  expect "p2.x" p2.x 540;
  expect "p2.w" p2.w 540;
  expect "p2.h" p2.h 767;
  let dir =
    choose_by_direction ~output_w:1920 ~output_h:1080 ~align:Align.Left ~spot:Spot1
  in
  assert (dir ~dir:Right = Spot2);
  assert (dir ~dir:Left = Spot1);
  assert (dir ~dir:Up = Spot2);
  assert (dir ~dir:Down = Spot3);
  let pdir =
    choose_by_direction ~output_w:1080 ~output_h:1920 ~align:Align.Left ~spot:Spot1
  in
  assert (pdir ~dir:Left = Spot3);
  assert (pdir ~dir:Right = Spot2);
  assert (pdir ~dir:Up = Spot1);
  assert (pdir ~dir:Down = Spot2);
  let smart w h = smart_spot ~output:wide ~config ~width:w ~height:h in
  (* Side spots are both 767 wide; spot 3 is one pixel shorter than spot 2. *)
  assert (smart 100 100 = Spot3);
  assert (smart 700 540 = Spot2);
  assert (smart 768 100 = Spot1);
  let outputs = [ 0, box 0 0 1920 1080; 1, box 1920 0 1920 1080 ] in
  let next =
    choose_output_by_direction ~outputs ~current:(box 0 0 1920 1080) ~dir:Right
  in
  assert (next = Some 1);
  Printf.printf "layout ok\n%!"
;;
