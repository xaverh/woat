(lang dune 3.21)

; SPDX-FileCopyrightText: © 2026 Ricardo Mapurunga Junior
; SPDX-License-Identifier: 0BSD

(name tinyrwm)

(generate_opam_files true)

(source
 (codeberg river/tinyrwm))

(authors "Ricardo Mapurunga Junior <ricardomapurungajunior@proton.me>")

(maintainers "Ricardo Mapurunga Junior <ricardomapurungajunior@proton.me>")

(license 0BSD)

(package
 (name tinyrwm)
 (synopsis "Tinyrwm implementation in Ocaml")
 (depends
  ocaml
  wayland
  xkbcommon
  eio_main
  (ocamlformat :with-dev-setup))
 (tags
  ("window manager" "river")))
