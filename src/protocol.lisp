(in-package #:object-store-protocol)

(defclass object-store () ())

(defvar *object-store* nil)

(defclass object-stat ()
  ((key :initarg :key :reader object-stat-key)
   (size :initarg :size :reader object-stat-size :initform 0)
   (etag :initarg :etag :reader object-stat-etag :initform nil)
   (content-type :initarg :content-type :reader object-stat-content-type
                 :initform "application/octet-stream")
   (last-modified :initarg :last-modified :reader object-stat-last-modified
                  :initform nil)
   (metadata :initarg :metadata :reader object-stat-metadata :initform nil)))

(defun object-stat-p (x)
  (typep x 'object-stat))

(defun make-object-stat (&key key (size 0) etag
                           (content-type "application/octet-stream")
                           last-modified metadata)
  (check-type key string)
  (make-instance 'object-stat
                 :key key :size size :etag etag
                 :content-type content-type
                 :last-modified last-modified
                 :metadata metadata))

(defclass object-listing ()
  ((objects :initarg :objects :reader object-listing-objects :initform nil)
   (continuation-token :initarg :continuation-token
                       :reader object-listing-continuation-token
                       :initform nil)
   (truncated-p :initarg :truncated-p :reader object-listing-truncated-p
                :initform nil)))

(defun object-listing-p (x)
  (typep x 'object-listing))

(defun make-object-listing (&key objects continuation-token truncated-p)
  (make-instance 'object-listing
                 :objects objects
                 :continuation-token continuation-token
                 :truncated-p truncated-p))

(defun coerce-object-octets (data)
  "DATA is an octet vector, string, or binary/character stream.
   Strings and character streams are encoded as UTF-8."
  (etypecase data
    ((vector (unsigned-byte 8))
     (coerce data '(simple-array (unsigned-byte 8) (*))))
    (string
     (coerce (encoding-protocol:encode data :encoding :utf-8)
             '(simple-array (unsigned-byte 8) (*))))
    (stream
     (if (subtypep (stream-element-type data) 'character)
         (coerce-object-octets (with-output-to-string (o)
                                 (loop for c = (read-char data nil nil)
                                       while c
                                       do (write-char c o))))
         (let ((out (make-array 0 :element-type '(unsigned-byte 8)
                                :adjustable t :fill-pointer 0))
               (buf (make-array 4096 :element-type '(unsigned-byte 8))))
           (loop for n = (read-sequence buf data)
                 while (plusp n)
                 do (loop for i below n
                          do (vector-push-extend (aref buf i) out)))
           (coerce out '(simple-array (unsigned-byte 8) (*))))))))

(defun %wrap-io-input (underlying)
  "Soft-use io-protocol: wrap UNDERLYING as a binary object-input-stream."
  (let* ((pkg (find-package :io-protocol))
         (make (and pkg (find-symbol "MAKE-OBJECT-INPUT-STREAM" pkg))))
    (if (and make (fboundp make))
        (funcall make underlying :element-type '(unsigned-byte 8))
        underlying)))

(defun emit-object-body (octets &key stream)
  "Return OCTETS, write them to STREAM, or (STREAM T) return octets + optional
   io-protocol wrapper. STREAM a stream → write and return that stream."
  (let ((octets (coerce-object-octets octets)))
    (cond
      ((null stream) octets)
      ((eq stream t)
       (values octets (%wrap-io-input nil)))
      ((streamp stream)
       (if (subtypep (stream-element-type stream) 'character)
           (loop for b across octets do (write-char (code-char b) stream))
           (loop for b across octets do (write-byte b stream)))
       stream)
      (t (error 'object-store-error
                :message (format nil "not a stream designator: ~s" stream))))))

(defun call-with-object-store-retry (fn)
  "Establish RETRY around FN (ASDF convention)."
  (loop
    (restart-case (return (funcall fn))
      (retry ()
        :report "Retry the object-store operation"))))

(defgeneric put-object (store key data &key content-type metadata
                          if-match if-none-match)
  (:documentation "Store DATA (octets, string, or stream) at KEY.
   → OBJECT-STAT. IF-MATCH / IF-NONE-MATCH are etag preconditions."))

(defgeneric get-object (store key &key stream)
  (:documentation "Fetch KEY. Default → octet vector.
   STREAM a stream writes octets there. STREAM T → octets (and io-protocol
   wrapper when that system is loaded). Missing → OBJECT-NOT-FOUND."))

(defgeneric delete-object (store key &key)
  (:documentation "Delete KEY. Missing → OBJECT-NOT-FOUND (USE-VALUE / RETRY)."))

(defgeneric list-objects (store &key prefix continuation-token max-keys)
  (:documentation "Paged listing. → OBJECT-LISTING.
   PREFIX filters keys; CONTINUATION-TOKEN resumes."))

(defgeneric head-object (store key &key)
  (:documentation "Metadata only. → OBJECT-STAT. Missing → OBJECT-NOT-FOUND."))

(defgeneric presign-url (store key &key method expires)
  (:documentation "Time-limited URL string. METHOD defaults :get.
   EXPIRES is seconds from now."))

(defgeneric create-multipart-upload (store key &key content-type metadata)
  (:documentation "→ upload-id string."))

(defgeneric upload-part (store key upload-id part-number data &key)
  (:documentation "Upload one part. PART-NUMBER is 1-based. → etag string."))

(defgeneric complete-multipart-upload (store key upload-id parts &key)
  (:documentation "PARTS is a list of (part-number . etag) or (part-number etag).
   → OBJECT-STAT."))

(defgeneric abort-multipart-upload (store key upload-id &key)
  (:documentation "Discard an in-progress multipart upload."))
