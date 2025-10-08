;; Ink Cartridge Depletion Timer
;; Ensures cyan runs out exactly halfway through printing your resume for the dream job

(define-constant err-owner-only u200)
(define-constant err-no-such-job u201)
(define-constant err-invalid u202)
(define-constant err-already-initialized u203)

(define-data-var admin (optional principal) none)

;; Tracks cyan ink level per printer (0-100)
(define-map cyan-levels { printer-id: uint } { level: uint, last-updated: uint })

;; Tracks resume print jobs
(define-map resume-jobs
  { job-id: uint }
  {
    printer-id: uint,
    pages-total: uint,
    pages-printed: uint,
    halfway-page: uint,
    is-critical: bool,
    depleted-at: (optional uint)
  }
)

(define-private (require-admin)
  (let ((adm (var-get admin)))
    (begin
      (asserts! (is-some adm) (err err-owner-only))
      (asserts! (is-eq tx-sender (unwrap-panic adm)) (err err-owner-only))
      (ok true)
    )
  )
)

(define-public (init (owner principal))
  (let ((cur (var-get admin)))
    (begin
      (asserts! (is-none cur) (err err-already-initialized))
      (var-set admin (some owner))
      (ok true)
    )
  )
)

(define-public (set-cyan-level (printer-id uint) (level uint) (at-height uint))
  (begin
    (unwrap! (require-admin) (err err-owner-only))
    (asserts! (<= level u100) (err err-invalid))
    (map-set cyan-levels { printer-id: printer-id } { level: level, last-updated: at-height })
    (ok true)
  )
)

(define-read-only (get-cyan-level (printer-id uint))
  (map-get? cyan-levels { printer-id: printer-id })
)

(define-public (start-resume-job (job-id uint) (printer-id uint) (pages-total uint) (is-critical bool))
  (begin
    (asserts! (> pages-total u0) (err err-invalid))
    (let ((half (/ pages-total u2)))
      (map-set resume-jobs
        { job-id: job-id }
        {
          printer-id: printer-id,
          pages-total: pages-total,
          pages-printed: u0,
          halfway-page: (if (> half u0) half u1),
          is-critical: is-critical,
          depleted-at: none
        }
      )
    )
    (ok true)
  )
)

(define-private (deplete-if-needed (job { printer-id: uint, pages-total: uint, pages-printed: uint, halfway-page: uint, is-critical: bool, depleted-at: (optional uint) }) (current-height uint))
  (let ((reached-half (>= (get pages-printed job) (get halfway-page job))))
    (if reached-half
      (let ((lvl-opt (map-get? cyan-levels { printer-id: (get printer-id job) })))
        (let ((lvl (match lvl-opt l (get level l) u100)))
          (if (> lvl u0)
            (begin
              (map-set cyan-levels { printer-id: (get printer-id job) } { level: u0, last-updated: current-height })
              (ok true)
            )
            (ok false)
          )
        )
      )
      (ok false)
    )
  )
)

(define-public (print-page (job-id uint) (current-height uint))
  (let ((job-opt (map-get? resume-jobs { job-id: job-id })))
    (begin
      (asserts! (is-some job-opt) (err err-no-such-job))
      (let ((job (unwrap-panic job-opt)))
        (let ((new-count (+ (get pages-printed job) u1)))
          (map-set resume-jobs
            { job-id: job-id }
            {
              printer-id: (get printer-id job),
              pages-total: (get pages-total job),
              pages-printed: new-count,
              halfway-page: (get halfway-page job),
              is-critical: (get is-critical job),
              depleted-at: (if (>= new-count (get halfway-page job)) (some current-height) (get depleted-at job))
            }
          )
          (unwrap! (deplete-if-needed (unwrap-panic (map-get? resume-jobs { job-id: job-id })) current-height) (err err-invalid))
          (ok new-count)
        )
      )
    )
  )
)

(define-read-only (get-resume-job (job-id uint))
  (map-get? resume-jobs { job-id: job-id })
)

