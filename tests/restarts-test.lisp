(in-package #:object-store-protocol/tests)

(deftest not-found-use-value
  (let ((s (object-store-protocol:make-in-memory-object-store))
        (got nil))
    (handler-bind ((object-store-protocol:object-not-found
                    (lambda (c)
                      (use-value (object-store-protocol:coerce-object-octets "fallback") c))))
      (setf got (object-store-protocol:get-object s "missing")))
    (ok (equalp (object-store-protocol:coerce-object-octets "fallback") got))))

(deftest not-found-signals
  (let ((s (object-store-protocol:make-in-memory-object-store)))
    (ok (signals (object-store-protocol:get-object s "nope")
                 'object-store-protocol:object-not-found))))

(deftest retry-after-put
  (let ((s (object-store-protocol:make-in-memory-object-store))
        (n 0)
        (got nil))
    (handler-bind ((object-store-protocol:object-not-found
                    (lambda (c)
                      (declare (ignore c))
                      (incf n)
                      (object-store-protocol:put-object s "later" "ok")
                      (invoke-restart 'object-store-protocol::retry))))
      (setf got (object-store-protocol:get-object s "later")))
    (ok (= 1 n))
    (ok (equalp (object-store-protocol:coerce-object-octets "ok") got))))
