(lang dune 3.21)

(name woat)

(source
 (github xaverh/woat))

(authors
 "Xaver Hellauer <xaver@hellauer.bayern>"
 "Grok <grok@x.ai>")

(maintainers "Xaver Hellauer <xaver@hellauer.bayern>")

(license 0BSD)

(package
 (name woat)
 (synopsis "Obstinate asymmetric tiler for river")
 (description
  "A static three-spot window manager for the river Wayland compositor. The layout follows xoat: one large tile and an asymmetric stack, and windows do not move unless asked.")
 (depends
  ocaml
  dune
  wayland
  xkbcommon
  eio_main
  (ocamlformat :with-dev-setup))
 (tags
  ("window manager" "river" "wayland")))
