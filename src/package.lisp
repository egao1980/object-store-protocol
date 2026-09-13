(defpackage #:object-store-protocol
  (:use #:cl)
  (:nicknames #:stack-object-store)
  (:export #:object-store-error
           #:object-store-error-message
           #:object-store-error-key
           #:object-store-error-store
           #:object-not-found
           #:object-precondition-failed
           #:object-precondition-failed-etag

           #:object-store
           #:*object-store*

           #:object-stat
           #:object-stat-p
           #:object-stat-key
           #:object-stat-size
           #:object-stat-etag
           #:object-stat-content-type
           #:object-stat-last-modified
           #:object-stat-metadata
           #:make-object-stat

           #:object-listing
           #:object-listing-p
           #:object-listing-objects
           #:object-listing-continuation-token
           #:object-listing-truncated-p
           #:make-object-listing

           #:put-object
           #:get-object
           #:delete-object
           #:list-objects
           #:head-object
           #:presign-url
           #:create-multipart-upload
           #:upload-part
           #:complete-multipart-upload
           #:abort-multipart-upload

           #:in-memory-object-store
           #:make-in-memory-object-store
           #:use-in-memory-object-store
           #:call-with-object-store-retry
           #:coerce-object-octets
           #:emit-object-body))

(in-package #:object-store-protocol)
