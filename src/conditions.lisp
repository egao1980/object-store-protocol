(in-package #:object-store-protocol)

(define-condition object-store-error (error)
  ((message :initarg :message :reader object-store-error-message :initform nil)
   (key :initarg :key :reader object-store-error-key :initform nil)
   (store :initarg :store :reader object-store-error-store :initform nil))
  (:report (lambda (c s)
             (format s "object-store error~@[: ~a~]"
                     (object-store-error-message c)))))

(define-condition object-not-found (object-store-error)
  ()
  (:report (lambda (c s)
             (format s "object not found~@[ ~s~]~@[: ~a~]"
                     (object-store-error-key c)
                     (object-store-error-message c)))))

(define-condition object-precondition-failed (object-store-error)
  ((etag :initarg :etag :reader object-precondition-failed-etag :initform nil))
  (:report (lambda (c s)
             (format s "object precondition failed~@[ for ~s~]~@[: ~a~]"
                     (object-store-error-key c)
                     (object-store-error-message c)))))
