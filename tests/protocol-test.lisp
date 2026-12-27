(in-package #:object-store-protocol/tests)

(defun %store ()
  (object-store-protocol:make-in-memory-object-store))

(deftest put-get-head-delete
  (let ((s (%store)))
    (let ((stat (object-store-protocol:put-object s "k" "hello"
                                                  :content-type "text/plain")))
      (ok (object-store-protocol:object-stat-p stat))
      (ok (string= "k" (object-store-protocol:object-stat-key stat)))
      (ok (= 5 (object-store-protocol:object-stat-size stat)))
      (ok (stringp (object-store-protocol:object-stat-etag stat))))
    (let ((body (object-store-protocol:get-object s "k")))
      (ok (equalp (object-store-protocol:coerce-object-octets "hello") body)))
    (let ((head (object-store-protocol:head-object s "k")))
      (ok (string= "text/plain" (object-store-protocol:object-stat-content-type head))))
    (ok (object-store-protocol:delete-object s "k"))
    (ok (signals (object-store-protocol:get-object s "k")
                 'object-store-protocol:object-not-found))))

(deftest list-paged-prefix
  (let ((s (%store)))
    (object-store-protocol:put-object s "a/1" "1")
    (object-store-protocol:put-object s "a/2" "2")
    (object-store-protocol:put-object s "b/3" "3")
    (let ((all (object-store-protocol:list-objects s :prefix "a/")))
      (ok (= 2 (length (object-store-protocol:object-listing-objects all))))
      (ok (not (object-store-protocol:object-listing-truncated-p all))))
    (let ((page1 (object-store-protocol:list-objects s :prefix "a/" :max-keys 1)))
      (ok (= 1 (length (object-store-protocol:object-listing-objects page1))))
      (ok (object-store-protocol:object-listing-truncated-p page1))
      (let ((page2 (object-store-protocol:list-objects
                    s :prefix "a/" :max-keys 1
                    :continuation-token
                    (object-store-protocol:object-listing-continuation-token page1))))
        (ok (= 1 (length (object-store-protocol:object-listing-objects page2))))
        (ok (not (equal (object-store-protocol:object-stat-key
                         (first (object-store-protocol:object-listing-objects page1)))
                        (object-store-protocol:object-stat-key
                         (first (object-store-protocol:object-listing-objects page2))))))))))

(deftest get-object-stream
  (let ((s (%store)))
    (object-store-protocol:put-object s "s" "xyz")
    (let ((out (make-string-output-stream)))
      (object-store-protocol:get-object s "s" :stream out)
      (ok (string= "xyz" (get-output-stream-string out))))))

(deftest multipart-roundtrip
  (let ((s (%store)))
    (let ((id (object-store-protocol:create-multipart-upload s "big" :content-type "text/plain")))
      (ok (stringp id))
      (let ((e1 (object-store-protocol:upload-part s "big" id 1 "hel"))
            (e2 (object-store-protocol:upload-part s "big" id 2 "lo")))
        (ok (stringp e1))
        (ok (stringp e2))
        (let ((stat (object-store-protocol:complete-multipart-upload
                     s "big" id (list (cons 1 e1) (cons 2 e2)))))
          (ok (object-store-protocol:object-stat-p stat))
          (ok (equalp (object-store-protocol:coerce-object-octets "hello")
                      (object-store-protocol:get-object s "big"))))))))

(deftest abort-multipart
  (let ((s (%store)))
    (let ((id (object-store-protocol:create-multipart-upload s "x")))
      (object-store-protocol:upload-part s "x" id 1 "nope")
      (ok (object-store-protocol:abort-multipart-upload s "x" id))
      (ok (signals (object-store-protocol:complete-multipart-upload s "x" id nil)
                   'object-store-protocol:object-store-error)))))

(deftest presign-memory
  (let ((s (%store)))
    (ok (search "memory://k" (object-store-protocol:presign-url s "k")))))

(deftest if-none-match
  (let ((s (%store)))
    (object-store-protocol:put-object s "k" "a")
    (ok (signals (object-store-protocol:put-object s "k" "b" :if-none-match t)
                 'object-store-protocol:object-precondition-failed))))

(deftest etag-follows-content
  "#3: equal-length bodies get different etags; a stale :if-match signals."
  (let* ((s (object-store-protocol:make-in-memory-object-store))
         (e1 (object-store-protocol:object-stat-etag
              (object-store-protocol:put-object s "k" "aaaa")))
         (e2 (object-store-protocol:object-stat-etag
              (object-store-protocol:put-object s "k" "bbbb"))))
    (ok (string/= e1 e2))
    (ok (string= "\"74b87337454200d4d33f80c4663dc5e5\"" e1) "S3 shape: quoted MD5 hex")
    (ok (signals (object-store-protocol:put-object s "k" "cccc" :if-match e1)
                 'object-store-protocol:object-precondition-failed))
    (ok (object-store-protocol:put-object s "k" "cccc" :if-match e2))
    (ok (string= e1 (object-store-protocol:object-stat-etag
                     (object-store-protocol:put-object s "j" "aaaa")))
        "same body, same etag")))

(deftest string-octets-are-utf-8
  (ok (equalp #(195 169) (object-store-protocol:coerce-object-octets "é")))
  (ok (equalp #(208 182) (object-store-protocol:coerce-object-octets "ж")))
  (ok (equalp #(104 105) (object-store-protocol:coerce-object-octets "hi")))
  (with-input-from-string (in "é")
    (ok (equalp #(195 169) (object-store-protocol:coerce-object-octets in))))
  (let ((s (%store)))
    (let ((stat (object-store-protocol:put-object s "u" "жé")))
      (ok (= 4 (object-store-protocol:object-stat-size stat))))
    (ok (equalp #(208 182 195 169) (object-store-protocol:get-object s "u")))))

;;; #7: a binary stream longer than one read.
(deftest stream-octets
  (dolist (size '(0 3 4096 70000))
    (let ((octets (make-array size :element-type '(unsigned-byte 8))))
      (dotimes (i size) (setf (aref octets i) (mod i 251)))
      (buffer-protocol:with-input-from-octets (in octets)
        (let ((read (object-store-protocol:coerce-object-octets in)))
          (ok (equalp octets read) (format nil "~D octets" size))
          (ok (typep read '(simple-array (unsigned-byte 8) (*)))))))))
