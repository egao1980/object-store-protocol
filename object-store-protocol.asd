(defsystem "object-store-protocol"
  :version "0.1.3"
  :description "CLOS object-store protocol for cl-stack (S3-shaped GFs + in-memory store)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("encoding-protocol"
               (:version "buffer-protocol" "0.6.0")
               ;; Built-in MD5 for etags.
               (:version "crypto-protocol" "0.10.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "conditions")
               (:file "protocol")
               (:file "memory"))
  :in-order-to ((test-op (test-op "object-store-protocol/tests"))))

(defsystem "object-store-protocol/tests"
  :depends-on ("object-store-protocol" (:version "rove" "0.15.1") (:version "rove-fixtures" "0.1.2"))
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "protocol-test")
               (:file "restarts-test"))
  :perform (test-op (o c)
             (unless (symbol-call :rove :run c)
               (error "tests failed for ~A" (component-name c)))))
