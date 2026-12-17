(in-package #:object-store-protocol)

(defclass stored-object ()
  ((bytes :initarg :bytes :accessor stored-object-bytes)
   (etag :initarg :etag :accessor stored-object-etag)
   (content-type :initarg :content-type :accessor stored-object-content-type
                 :initform "application/octet-stream")
   (last-modified :initarg :last-modified :accessor stored-object-last-modified)
   (metadata :initarg :metadata :accessor stored-object-metadata :initform nil)))

(defun %etag-for (bytes)
  "S3-shaped etag: quoted lowercase MD5 hex of the content. Built-in MD5
   (no backend): a checksum, not security."
  (format nil "\"~(~a~)\""
          (encoding-protocol:encode
           (crypto-protocol:digest bytes :algorithm :md5 :backend nil)
           :encoding :base16)))

(defun %stat-of (key obj)
  (make-object-stat :key key
                    :size (length (stored-object-bytes obj))
                    :etag (stored-object-etag obj)
                    :content-type (stored-object-content-type obj)
                    :last-modified (stored-object-last-modified obj)
                    :metadata (copy-list (stored-object-metadata obj))))

(defclass in-memory-object-store (object-store)
  ((table :initform (make-hash-table :test #'equal)
          :accessor in-memory-object-store-table)
   (uploads :initform (make-hash-table :test #'equal)
            :accessor in-memory-object-store-uploads)
   (upload-counter :initform 0 :accessor in-memory-object-store-upload-counter)))

(defun make-in-memory-object-store ()
  (make-instance 'in-memory-object-store))

(defun use-in-memory-object-store ()
  (setf *object-store* (make-in-memory-object-store)))

(defun %lookup (store key)
  (gethash key (in-memory-object-store-table store)))

(defun %check-preconditions (store key if-match if-none-match)
  (let ((obj (%lookup store key)))
    (when (and if-none-match obj)
      (when (or (eq if-none-match t)
                (and (stringp if-none-match)
                     (or (string= if-none-match "*")
                         (string= if-none-match (stored-object-etag obj)))))
        (restart-case
            (error 'object-precondition-failed
                   :key key :store store
                   :etag (stored-object-etag obj)
                   :message "if-none-match failed")
          (use-value (value)
            :report "Use a supplied object-stat"
            (return-from %check-preconditions value)))))
    (when if-match
      (unless (and obj
                   (or (eq if-match t)
                       (string= if-match (stored-object-etag obj))))
        (restart-case
            (error 'object-precondition-failed
                   :key key :store store
                   :etag (and obj (stored-object-etag obj))
                   :message "if-match failed")
          (use-value (value)
            :report "Use a supplied object-stat"
            (return-from %check-preconditions value)))))
    nil))

(defmethod put-object ((store in-memory-object-store) key data
                       &key (content-type "application/octet-stream")
                         metadata if-match if-none-match)
  (check-type key string)
  (call-with-object-store-retry
   (lambda ()
     (let ((pre (%check-preconditions store key if-match if-none-match)))
       (when (object-stat-p pre)
         (return-from put-object pre)))
     (let* ((bytes (coerce-object-octets data))
            (obj (make-instance 'stored-object
                                :bytes bytes
                                :etag (%etag-for bytes)
                                :content-type (or content-type
                                                  "application/octet-stream")
                                :last-modified (get-universal-time)
                                :metadata (copy-list metadata))))
       (setf (gethash key (in-memory-object-store-table store)) obj)
       (%stat-of key obj)))))

(defmethod get-object ((store in-memory-object-store) key &key stream)
  (check-type key string)
  (call-with-object-store-retry
   (lambda ()
     (let ((obj (%lookup store key)))
       (unless obj
         (restart-case
             (error 'object-not-found :key key :store store
                    :message (format nil "no object ~s" key))
           (use-value (value)
             :report "Use a supplied object body"
             (return-from get-object
               (emit-object-body value :stream stream)))))
       (emit-object-body (stored-object-bytes obj) :stream stream)))))

(defmethod delete-object ((store in-memory-object-store) key &key)
  (check-type key string)
  (call-with-object-store-retry
   (lambda ()
     (unless (%lookup store key)
       (restart-case
           (error 'object-not-found :key key :store store
                  :message (format nil "no object ~s" key))
         (use-value (value)
           :report "Treat as deleted / use supplied value"
           (return-from delete-object value))))
     (remhash key (in-memory-object-store-table store))
     t)))

(defmethod head-object ((store in-memory-object-store) key &key)
  (check-type key string)
  (call-with-object-store-retry
   (lambda ()
     (let ((obj (%lookup store key)))
       (unless obj
         (restart-case
             (error 'object-not-found :key key :store store
                    :message (format nil "no object ~s" key))
           (use-value (value)
             :report "Use a supplied object-stat"
             (return-from head-object value))))
       (%stat-of key obj)))))

(defmethod list-objects ((store in-memory-object-store)
                         &key prefix continuation-token (max-keys 1000))
  (let* ((max-keys (or max-keys 1000))
         (keys (sort (loop for k being the hash-keys
                           of (in-memory-object-store-table store)
                           when (or (null prefix)
                                    (and (<= (length prefix) (length k))
                                         (string= prefix k :end2 (length prefix))))
                             collect k)
                     #'string<))
         (start (if continuation-token
                    (or (position continuation-token keys :test #'string=)
                        0)
                    0))
         (slice (subseq keys start (min (length keys) (+ start max-keys))))
         (more (> (length keys) (+ start max-keys)))
         (next (when more
                 (nth (+ start max-keys) keys)))
         (stats (mapcar (lambda (k)
                          (%stat-of k (%lookup store k)))
                        slice)))
    (make-object-listing :objects stats
                         :continuation-token next
                         :truncated-p more)))

(defmethod presign-url ((store in-memory-object-store) key
                        &key (method :get) (expires 3600))
  (declare (ignore method expires))
  (format nil "memory://~a" key))

(defmethod create-multipart-upload ((store in-memory-object-store) key
                                    &key content-type metadata)
  (check-type key string)
  (let ((id (format nil "mp-~d" (incf (in-memory-object-store-upload-counter store)))))
    (setf (gethash id (in-memory-object-store-uploads store))
          (list :key key :content-type content-type :metadata metadata :parts nil))
    id))

(defmethod upload-part ((store in-memory-object-store) key upload-id part-number data
                        &key)
  (check-type part-number (integer 1 *))
  (let ((up (gethash upload-id (in-memory-object-store-uploads store))))
    (unless up
      (error 'object-store-error
             :key key :store store
             :message (format nil "unknown multipart upload ~s" upload-id)))
    (unless (string= key (getf up :key))
      (error 'object-store-error
             :key key :store store
             :message "multipart key mismatch"))
    (let* ((bytes (coerce-object-octets data))
           (etag (%etag-for bytes)))
      (setf (getf (gethash upload-id (in-memory-object-store-uploads store)) :parts)
            (acons part-number (cons etag bytes)
                   (remove part-number (getf up :parts) :key #'car)))
      etag)))

(defmethod complete-multipart-upload ((store in-memory-object-store) key upload-id
                                      parts &key)
  (let ((up (gethash upload-id (in-memory-object-store-uploads store))))
    (unless up
      (error 'object-store-error
             :key key :store store
             :message (format nil "unknown multipart upload ~s" upload-id)))
    (let* ((stored (getf up :parts))
           (ordered (sort (copy-list stored) #'< :key #'car))
           (bytes (apply #'concatenate '(simple-array (unsigned-byte 8) (*))
                         (mapcar #'cddr ordered))))
      (when parts
        (dolist (p parts)
          (let* ((n (if (consp p) (car p) p))
                 (want (if (and (consp p) (consp (cdr p)))
                           (cadr p)
                           (cdr p)))
                 (got (car (cdr (assoc n stored)))))
            (when (and want got (not (string= want got)))
              (error 'object-store-error
                     :key key :store store
                     :message (format nil "part ~a etag mismatch" n))))))
      (remhash upload-id (in-memory-object-store-uploads store))
      (put-object store key bytes
                  :content-type (getf up :content-type)
                  :metadata (getf up :metadata)))))

(defmethod abort-multipart-upload ((store in-memory-object-store) key upload-id &key)
  (declare (ignore key))
  (remhash upload-id (in-memory-object-store-uploads store))
  t)
