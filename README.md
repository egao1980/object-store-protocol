# object-store-protocol

Lispy **CLOS** object-store API for [cl-stack](https://github.com/egao1980/cl-stack) — S3-shaped get/put/list/head, presigned URLs, multipart.

| System | Role | Repo |
|--------|------|------|
| `object-store-protocol` (`stack-object-store`) | Protocol + in-memory store | this repo |
| `object-store-backend-s3` | SigV4 S3 / MinIO | [`egao1980/object-store-backend-s3`](https://github.com/egao1980/object-store-backend-s3) |

```lisp
(asdf:load-system "object-store-protocol")

(let ((store (stack-object-store:make-in-memory-object-store)))
  (stack-object-store:put-object store "a/b.txt" "hello")
  (stack-object-store:get-object store "a/b.txt")
  ;; → #(104 101 108 108 111)
  (stack-object-store:list-objects store :prefix "a/"))
```

| GF | Notes |
|----|--------|
| `put-object` | octets, string, or stream; `:if-match` / `:if-none-match` |
| `get-object` | octets, or write to `:stream`; missing → `object-not-found` |
| `delete-object` / `head-object` | missing → `object-not-found` |
| `list-objects` | paged; `:prefix` `:continuation-token` `:max-keys` |
| `presign-url` | time-limited URL (memory store → `memory://key`) |
| `create-multipart-upload` / `upload-part` / `complete-multipart-upload` / `abort-multipart-upload` | 1-based part numbers |

Conditions: `object-store-error`, `object-not-found`, `object-precondition-failed`. Restarts: `use-value`, `retry`.

`get-object` returns octet vectors by default. When `io-protocol` is loaded, a binary `object-input-stream` wrapper is available as a soft-use.

## License

MIT — see [LICENSE](LICENSE).
