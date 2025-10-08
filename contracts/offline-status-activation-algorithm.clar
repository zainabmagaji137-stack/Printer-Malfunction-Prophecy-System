;; Offline Status Activation Algorithm
;; Makes printer go mysteriously offline only when printing tax documents near the deadline

(define-constant err-owner-only u300)
(define-constant err-invalid u301)

(define-data-var owner (optional principal) none)

;; Registered printers
(define-map printers { id: uint } { is-online: bool, last-change: uint })

;; Document registry (for simple simulation)
(define-map documents { doc-id: uint }
  {
    owner: principal,
    is-tax: bool,
    created-at: uint
  }
)

;; Deadline configuration (block height based)
(define-data-var deadline-height uint u0)
(define-constant offline-window u80) ;; go offline if within 80 blocks of deadline

(define-private (require-owner)
  (let ((o (var-get owner)))
    (begin
      (asserts! (is-some o) (err err-owner-only))
      (asserts! (is-eq tx-sender (unwrap-panic o)) (err err-owner-only))
      (ok true)
    )
  )
)

(define-public (init (o principal))
  (let ((cur (var-get owner)))
    (begin
      (asserts! (is-none cur) (err err-invalid))
      (var-set owner (some o))
      (ok true)
    )
  )
)

(define-public (register-printer (id uint) (at-height uint))
  (begin
    (unwrap! (require-owner) (err err-owner-only))
    (map-set printers { id: id } { is-online: true, last-change: at-height })
    (ok true)
  )
)

(define-read-only (get-printer (id uint))
  (map-get? printers { id: id })
)

(define-public (set-deadline (h uint))
  (begin
    (unwrap! (require-owner) (err err-owner-only))
    (asserts! (> h u0) (err err-invalid))
    (var-set deadline-height h)
    (ok true)
  )
)

(define-public (register-document (doc-id uint) (is-tax bool) (created-at uint))
  (begin
    (map-set documents { doc-id: doc-id } { owner: tx-sender, is-tax: is-tax, created-at: created-at })
    (ok true)
  )
)

(define-read-only (get-document (doc-id uint))
  (map-get? documents { doc-id: doc-id })
)

(define-private (within-deadline-window (h uint))
  (let ((d (var-get deadline-height)))
    (<= (if (>= h d) u0 (- d h)) offline-window)
  )
)

(define-public (attempt-print (id uint) (doc-id uint) (current-height uint))
  (let ((p (map-get? printers { id: id })))
    (begin
      (asserts! (is-some p) (err err-invalid))
      (let ((pr (unwrap-panic p)))
        (let ((doc (map-get? documents { doc-id: doc-id })))
          (asserts! (is-some doc) (err err-invalid))
          (let ((d (unwrap-panic doc)))
            (let ((should-offline (and (get is-tax d) (within-deadline-window current-height))))
              (if should-offline
                (map-set printers { id: id } { is-online: false, last-change: current-height })
                (map-set printers { id: id } { is-online: true, last-change: current-height })
              )
              (ok should-offline)
            )
          )
        )
      )
    )
  )
)

