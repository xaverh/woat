;;; Development environment for woat.
;;;
;;;   guix shell -m manifest.scm -- dune build --release
;;;
;;; Guix's dune is 3.19.1, and the default OCaml is 4.14.3. Guix's
;;; newest 5.x compiler is 5.4.1. This file builds OCaml 5.5.2 from
;;; the Inria release tarball, and dune 3.25, because this dune-project
;;; requires that dune. eio 1.6 requires OCaml 5.2 or newer.
;;; ocaml-wayland, ocaml-xkbcommon, and a current eio are not Guix
;;; packages, so they are defined here and built with that compiler.

(use-modules (gnu packages)
             (gnu packages ocaml)
             (guix base32)
             (guix build-system dune)
             (guix build-system ocaml)
             (guix download)
             (guix gexp)
             (guix packages)
             (guix profiles)
             (guix utils)
             ((guix licenses) #:prefix license:))

(define (guix-package name)
  (specification->package name))

;;; Guix stops at 5.4.1. Inherit that recipe and point it at 5.5.2.
;;; The GitHub release asset is a git-archive and omits testsuite/tests,
;;; so the inherited check phase fails. The Inria tarball has the tests
;;; and configure, so the ocaml-5.4 phases still apply.
(define ocaml-5.5
  (package
    (inherit ocaml-5.4)
    (version "5.5.2")
    (source
     (origin
       (method url-fetch)
       (uri "https://caml.inria.fr/pub/distrib/ocaml-5.5/ocaml-5.5.2.tar.xz")
       (sha256
        (base32 "038y0jmqz8f35jig3r9s4lvgl540am3ivrqzbyimsqlbmnxf20sm"))))))

(define findlib-5.5
  (package
    (inherit ocaml-findlib)
    (name "ocaml5.5-findlib")
    (native-inputs
     (list (guix-package "m4") ocaml-5.5))))

(define dune-3.25
  (package
    (inherit dune-bootstrap)
    (version "3.25.0")
    (source
     (origin
       (method url-fetch)
       (uri "https://github.com/ocaml/dune/releases/download/3.25.0/dune-3.25.0.tbz")
       (sha256
        (base32 "0fq1g6ypbkx0zvafk2wxxj3ys822myxf8rz63ad7c1c4z9wnfw0x"))))
    (arguments
     (ensure-keyword-arguments
      (package-arguments dune-bootstrap)
      `(#:ocaml ,ocaml-5.5
        #:findlib ,findlib-5.5)))
    (properties '())
    (synopsis "OCaml build system, version 3.25.0")))

;;; ocamlbuild 0.16.1 is the current release. Its CI covers OCaml
;;; through 5.3. The Makefile generates Makefile.config on the first
;;; build, which is what Guix's inherited phases already invoke.
(define ocamlbuild-5.5
  (package
    (inherit ocamlbuild)
    (version "0.16.1")
    (source
     (origin
       (method url-fetch)
       (uri "https://github.com/ocaml/ocamlbuild/archive/refs/tags/0.16.1.tar.gz")
       (sha256
        (base32 "1z6lndvimw7q7faza5bz6rdcyc9x2s5q3nz8d29zddwi55zqb9ib"))))
    (arguments
     (ensure-keyword-arguments
      (package-arguments ocamlbuild)
      `(#:ocaml ,ocaml-5.5
        #:findlib ,findlib-5.5)))))

;;; Topkg 1.1 is what current fmt and logs ask for at build time.
;;; opam-installer only copies the generated .install file. It does
;;; not need to be rebuilt for OCaml 5.5.
(define topkg-5.5
  (package
    (inherit ocaml-topkg)
    (version "1.1.1")
    (source
     (origin
       (method url-fetch)
       (uri "https://erratique.ch/software/topkg/releases/topkg-1.1.1.tbz")
       (sha256
        (base32 "1z7n2abmabc018b60ck41qqmfg9yxn3cj8lgf9f1p8nfr4nhdni0"))))
    (arguments
     `(#:tests? #f
       #:ocaml ,ocaml-5.5
       #:findlib ,findlib-5.5
       #:build-flags (list "build" "--pkg-name" "topkg" "--tests" "false")
       #:phases (modify-phases %standard-phases
                  (delete 'configure))))
    (native-inputs
     (list ocamlbuild-5.5 opam-installer))
    (propagated-inputs '())))

(define (topkg-inputs)
  (list ocamlbuild-5.5 topkg-5.5 opam-installer))

;;; Cmdliner 1.3 is the last 1.x release. wayland-scanner-ocaml uses
;;; the 1.1 Cmd API, which 2.x reworked. The Makefile is the bootstrap
;;; path and does not need ocamlbuild.
(define cmdliner-1.3
  (package
    (name "ocaml-cmdliner")
    (version "1.3.0")
    (source
     (origin
       (method url-fetch)
       (uri "https://erratique.ch/software/cmdliner/releases/cmdliner-1.3.0.tbz")
       (sha256
        (base32 "1fwc2rj6xfyihhkx4cn7zs227a74rardl262m2kzch5lfgsq10cf"))))
    (build-system ocaml-build-system)
    (arguments
     `(#:tests? #f
       #:ocaml ,ocaml-5.5
       #:findlib ,findlib-5.5
       #:make-flags
       ,#~(list (string-append "PREFIX=" #$output)
                (string-append "LIBDIR=" #$output
                               "/lib/ocaml/site-lib/cmdliner"))
       #:phases (modify-phases %standard-phases
                  (delete 'configure))))
    (home-page "https://erratique.ch/software/cmdliner")
    (synopsis "Declarative definition of command line interfaces for OCaml")
    (description
     "Cmdliner 1.3, built from the bootstrap Makefile. woat's Wayland
scanner uses the 1.x Cmd API.")
    (license license:isc)))

(define fmt-5.5
  (package
    (inherit ocaml-fmt)
    (arguments
     `(#:tests? #f
       #:ocaml ,ocaml-5.5
       #:findlib ,findlib-5.5
       #:build-flags (list "build" "--with-base-unix" "true"
                      "--with-cmdliner" "false")
       #:phases (modify-phases %standard-phases
                  (delete 'configure))))
    (native-inputs (topkg-inputs))
    (propagated-inputs '())))

(define logs-5.5
  (package
    (inherit ocaml-logs)
    (arguments
     `(#:tests? #f
       #:ocaml ,ocaml-5.5
       #:findlib ,findlib-5.5
       ;; Conf.with_pkg defaults to true and does not probe ocamlfind,
       ;; so every optional reporter is built unless it is turned off.
       ;; wayland's library only depends on logs itself.
       #:build-flags (list "build"
                      "--with-js_of_ocaml" "false"
                      "--with-fmt" "false"
                      "--with-cmdliner" "false"
                      "--with-lwt" "false"
                      "--with-base-threads" "false")
       #:phases (modify-phases %standard-phases
                  (delete 'configure))))
    (native-inputs (topkg-inputs))
    (propagated-inputs '())))

(define xmlm-5.5
  (package
    (inherit ocaml-xmlm)
    (arguments
     `(#:tests? #f
       #:ocaml ,ocaml-5.5
       #:findlib ,findlib-5.5
       #:build-flags (list "build")
       #:phases (modify-phases %standard-phases
                  (delete 'configure))))
    (native-inputs (topkg-inputs))))

(define hmap-5.5
  (package
    (inherit ocaml-hmap)
    (arguments
     `(#:tests? #f
       #:ocaml ,ocaml-5.5
       #:findlib ,findlib-5.5
       #:build-flags (list "build" "--tests" "false")
       #:phases (modify-phases %standard-phases
                  (delete 'configure))))
    (native-inputs (topkg-inputs))))

(define mtime-5.5
  (package
    (inherit ocaml-mtime)
    (arguments
     `(#:tests? #f
       #:ocaml ,ocaml-5.5
       #:findlib ,findlib-5.5
       #:build-flags (list "build")
       #:phases (modify-phases %standard-phases
                  (delete 'configure))))
    (native-inputs (topkg-inputs))
    (propagated-inputs '())))

;;; (using mdx ...) aborts dune unless the mdx plugin is installed.
;;; The plugin is only used by tests and examples.
(define drop-mdx-phase
  '(add-after 'unpack 'drop-mdx
     (lambda _
       (substitute* "dune-project"
         (("\\(using mdx [0-9.]+\\)") ""))
       (for-each (lambda (path)
                   (when (file-exists? path)
                     (if (file-is-directory? path)
                         (delete-file-recursively path)
                         (delete-file path))))
                 '("dune" "doc" "tests" "test" "bench" "fuzz" "stress"
                   "examples"
                   "lib_eio/tests" "lib_eio_linux/tests"
                   "lib_eio_posix/test" "lib_eio_windows/test")))))

(define* (dune-on-5.5 name version uri hash
                      #:key
                      (pkg name)
                      (propagated '())
                      (native '())
                      (inputs '())
                      (drop-mdx? #f)
                      (synopsis "")
                      (description "")
                      (home-page "")
                      (license license:isc))
  (package
    (name (string-append "ocaml-" name))
    (version version)
    (source
     (origin
       (method url-fetch)
       (uri uri)
       (sha256 (base32 hash))))
    (build-system dune-build-system)
    (arguments
     `(#:package ,pkg
       #:tests? #f
       #:ocaml ,ocaml-5.5
       #:findlib ,findlib-5.5
       #:dune ,dune-3.25
       ;; dune 3.25's -p already implies --release, and --release
       ;; expands to --root. A second --release repeats --root.
       ,@(if drop-mdx?
             `(#:phases (modify-phases %standard-phases
                          ,drop-mdx-phase))
             '())))
    (propagated-inputs propagated)
    (native-inputs native)
    (inputs inputs)
    (home-page home-page)
    (synopsis synopsis)
    (description description)
    (license license)))

(define csexp-1.5
  (dune-on-5.5
   "csexp" "1.5.2"
   "https://github.com/ocaml-dune/csexp/releases/download/1.5.2/csexp-1.5.2.tbz"
   "1zw7fxlhx5mnf09mrhzk0yf3m4bpiii51194j0cs8ya3pc2ds50s"
   #:synopsis "Canonical S-expressions"
   #:description "Parsing and printing of canonical S-expressions."
   #:home-page "https://github.com/ocaml-dune/csexp"
   #:license license:expat))

(define dune-configurator-3.25
  (package
    (inherit dune-3.25)
    (name "dune-configurator")
    (build-system dune-build-system)
    (arguments
     `(#:package "dune-configurator"
       #:tests? #f
       #:ocaml ,ocaml-5.5
       #:findlib ,findlib-5.5
       #:dune ,dune-3.25
       #:phases
       (modify-phases %standard-phases
         ;; The dune tree vendors csexp. Use the separate package.
         (add-before 'build 'remove-vendor
           (lambda _
             (delete-file-recursively "vendor/csexp")
             (delete-file-recursively "vendor/pp"))))))
    (propagated-inputs (list csexp-1.5))
    (synopsis "Dune helper for gathering system configuration")
    (description
     "dune-configurator 3.25, built from the same tarball as dune.")))

(define* (retarget p #:key (propagated '()) (native '()) (inputs '()))
  "Rebuild P with OCaml 5.5 and dune 3.25. Drop Guix's test inputs.
Do not add --release. Guix adds it when #:package is unset, and
dune 3.25's -p already implies it when #:package is set."
  (package
    (inherit p)
    (arguments
     (ensure-keyword-arguments
      (package-arguments p)
      `(#:ocaml ,ocaml-5.5
        #:findlib ,findlib-5.5
        #:dune ,dune-3.25
        #:tests? #f)))
    (propagated-inputs propagated)
    (native-inputs native)
    (inputs inputs)))

(define bigarray-compat-5.5
  (retarget ocaml-bigarray-compat))

(define cstruct-5.5
  (retarget ocaml-cstruct
            #:propagated (list bigarray-compat-5.5)))

(define bigstringaf-5.5
  (retarget ocaml-bigstringaf
            #:propagated (list bigarray-compat-5.5)
            #:native (list (guix-package "pkg-config"))))

(define optint-5.5
  (retarget ocaml-optint))

;;; psq's dune file lists the seq library. Guix's ocaml-seq is a META
;;; file pointing at the compiler's Seq module, so the 4.14 build of
;;; that dummy package is fine to reuse.
(define psq-5.5
  (retarget ocaml-psq
            #:propagated (list ocaml-seq)))

(define lwt-dllist-5.5
  (retarget ocaml-lwt-dllist))

(define thread-table-5.5
  (dune-on-5.5
   "thread-table" "1.0.0"
   "https://github.com/ocaml-multicore/thread-table/releases/download/1.0.0/thread-table-1.0.0.tbz"
   "1p8xp3ry1flzc39kir3ip9vwm4b0q366kajb5i2gjzarcf2di354"
   #:pkg "thread-table"
   #:synopsis "Lock-free thread-safe integer keyed hash table"
   #:description "Thread-id to value table used by domain-local-await."
   #:home-page "https://github.com/ocaml-multicore/thread-table"))

(define domain-local-await-5.5
  (dune-on-5.5
   "domain-local-await" "1.0.1"
   "https://github.com/ocaml-multicore/domain-local-await/releases/download/1.0.1/domain-local-await-1.0.1.tbz"
   "0vzsrmj3xcmd74qqyz10p3d334ckfb78dp5jajqf41ybacy12li9"
   #:pkg "domain-local-await"
   #:drop-mdx? #t
   #:propagated (list thread-table-5.5)
   #:synopsis "Scheduler-independent blocking"
   #:description "Blocking mechanism used by eio."
   #:home-page "https://github.com/ocaml-multicore/domain-local-await"))

(define uring-5.5
  (dune-on-5.5
   "uring" "2.15.1"
   "https://github.com/ocaml-multicore/ocaml-uring/releases/download/v2.15.1/uring-2.15.1.tbz"
   "1cf0vm223139nnx4xp9gn2791rr3285rs917iwmf4v43y90azf4g"
   #:pkg "uring"
   #:drop-mdx? #t
   #:propagated (list cstruct-5.5 fmt-5.5 optint-5.5)
   #:native (list dune-configurator-3.25)
   #:synopsis "OCaml bindings to Linux io_uring"
   #:description
    "ocaml-uring 2.15.1. eio_linux 1.6 accepts 2.15.0 and 2.15.1 only.
The build compiles the vendored liburing."
   #:home-page "https://github.com/ocaml-multicore/ocaml-uring"
   #:license (list license:isc license:expat)))

(define iomux-5.5
  (dune-on-5.5
   "iomux" "0.4"
   "https://github.com/ocaml-multicore/ocaml-iomux/releases/download/v0.4/iomux-0.4.tbz"
   "0ddb5dvsjimhhkhbmvj9ll3fhw0hn5v50lkhbj688xllanp3yf8y"
   #:pkg "iomux"
   #:native (list dune-configurator-3.25)
   #:synopsis "Bindings to poll and ppoll"
   #:description "Low-level IO multiplexer bindings used by eio_posix."
   #:home-page "https://github.com/ocaml-multicore/ocaml-iomux"))

(define eio-5.5
  (dune-on-5.5
   "eio" "1.6"
   "https://github.com/ocaml-multicore/eio/releases/download/v1.6/eio-1.6.tbz"
   "05avzf08sm9y0bbsjyf6zmcjnacvrbhxsqs895v42281nj34kw61"
   #:pkg "eio"
   #:drop-mdx? #t
   #:propagated (list bigstringaf-5.5 cstruct-5.5 lwt-dllist-5.5
                      optint-5.5 psq-5.5 fmt-5.5 hmap-5.5
                      domain-local-await-5.5 mtime-5.5)
   #:native (list dune-configurator-3.25)
   #:synopsis "Effect-based direct-style IO for OCaml"
   #:description "eio 1.6, the API woat's Wayland library is written against."
   #:home-page "https://github.com/ocaml-multicore/eio"))

(define eio-linux-5.5
  (package
    (inherit eio-5.5)
    (name "ocaml-eio-linux")
    (arguments
     (ensure-keyword-arguments
      (package-arguments eio-5.5)
      `(#:package "eio_linux")))
    (propagated-inputs
     (list eio-5.5 uring-5.5 fmt-5.5))
    ;; Stubs include lib_eio/unix/include, whose discover.exe needs
    ;; dune-configurator even when only the eio_linux package is built.
    (native-inputs (list dune-configurator-3.25))
    (synopsis "Linux io_uring backend for eio")
    (description "eio_linux 1.6.")))

(define eio-posix-5.5
  (package
    (inherit eio-5.5)
    (name "ocaml-eio-posix")
    (arguments
     (ensure-keyword-arguments
      (package-arguments eio-5.5)
      `(#:package "eio_posix")))
    (propagated-inputs
     (list eio-5.5 iomux-5.5 fmt-5.5))
    ;; Same discover.exe dependency as eio_linux, plus its own.
    (native-inputs (list dune-configurator-3.25))
    (synopsis "POSIX backend for eio")
    (description "eio_posix 1.6.")))

(define eio-main-5.5
  (package
    (inherit eio-5.5)
    (name "ocaml-eio-main")
    (arguments
     (ensure-keyword-arguments
      (package-arguments eio-5.5)
      `(#:package "eio_main")))
    (propagated-inputs
     (list eio-5.5 eio-linux-5.5 eio-posix-5.5))
    (native-inputs '())
    (synopsis "Selects an eio backend for this platform")
    (description "eio_main 1.6. On Linux this pulls in eio_linux.")))

(define wayland-2.3
  (dune-on-5.5
   "wayland" "2.3"
   "https://github.com/talex5/ocaml-wayland/releases/download/v2.3/wayland-2.3.tbz"
   "1838jkp56nwrrvgayvh2yg5prwpq8v9gqa0mk53p3yffyja7lqhh"
   #:pkg "wayland"
   #:propagated (list eio-5.5 logs-5.5 cstruct-5.5 fmt-5.5
                      cmdliner-1.3 xmlm-5.5)
   #:synopsis "Pure OCaml Wayland protocol library"
   #:description
    "ocaml-wayland 2.3. It does not link libwayland. The scanner is
wayland-scanner-ocaml."
   #:home-page "https://github.com/talex5/ocaml-wayland"
   #:license license:asl2.0))

(define xkbcommon-0.1
  (dune-on-5.5
   "xkbcommon" "0.1"
   "https://github.com/talex5/xkbcommon/releases/download/v0.1/xkbcommon-0.1.tbz"
   "0by7hmya7lxqma0gcmxm5ggy50ncna0d9r3ci6058apcr92fw7wr"
   #:pkg "xkbcommon"
   #:native (list dune-configurator-3.25 (guix-package "pkg-config"))
   #:propagated (list (guix-package "libxkbcommon"))
   #:synopsis "OCaml bindings to libxkbcommon"
   #:description "ocaml-xkbcommon 0.1."
   #:home-page "https://github.com/talex5/xkbcommon"
   #:license license:asl2.0))

(packages->manifest
 (append
  (list ocaml-5.5
        findlib-5.5
        dune-3.25
        wayland-2.3
        xkbcommon-0.1
        eio-main-5.5)
  (map guix-package
       '("gcc-toolchain"
         "pkg-config"
         "wayland"
         "libxkbcommon"
         "river"
         "foot"
         "fuzzel"))))
