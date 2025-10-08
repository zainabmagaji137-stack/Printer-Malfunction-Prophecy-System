;; Paper Jam Boarding Pass Detector
;; Guarantees paper jams occur exclusively when printing airline tickets 20 minutes before departure

;; Error codes
(define-constant err-owner-only u100)
(define-constant err-not-found u101)
(define-constant err-invalid-input u102)
(define-constant err-already-initialized u103)

;; Parameters (measured in blocks to avoid time assumptions)
(define-constant jam-trigger-window u40) ;; ~20 minutes if ~30s blocks
(define-constant max-jam-severity u10)

;; Admin ownership (lazy-init)
(define-data-var contract-owner (optional principal) none)

;; State
(define-data-var total-boarding-passes uint u0)
(define-data-var total-jams-triggered uint u0)
(define-data-var emergency-mode bool false)

;; Storage
(define-map boarding-passes
  { document-id: uint }
  {
    flight-number: (string-ascii 10),
    departure-time: uint,
    passenger-name: (string-ascii 50),
    gate: (string-ascii 5),
    print-attempt-time: uint,
    jam-triggered: bool,
    jam-severity: uint,
    stress-level: uint
  }
)

(define-map flight-schedules
  { flight-number: (string-ascii 10) }
  {
    departure-time: uint,
    destination: (string-ascii 30),
    gate: (string-ascii 5),
    boarding-time: uint,
    delay-status: bool
  }
)

(define-map printer-status
  { printer-id: uint }
  {
    is-jammed: bool,
    jam-severity: uint,
    last-jam-height: uint,
    jam-count: uint,
    paper-level: uint
  }
)

;; Utilities
(define-private (u-min (a uint) (b uint)) (if (< a b) a b))

(define-private (require-owner)
  (let ((owner-opt (var-get contract-owner)))
    (begin
      (asserts! (is-some owner-opt) (err err-owner-only))
      (asserts! (is-eq tx-sender (unwrap-panic owner-opt)) (err err-owner-only))
      (ok true)
    )
  )
)

(define-private (calculate-time-to-departure (current-height uint) (departure-height uint))
  (if (>= current-height departure-height)
    u0
    (- departure-height current-height)
  )
)

(define-private (calculate-jam-severity (time-to-departure uint) (stress-level uint))
  (let (
    (base-severity (if (<= time-to-departure jam-trigger-window) u8 u3))
    (stress-multiplier (/ stress-level u10))
  )
    (u-min max-jam-severity (+ base-severity stress-multiplier))
  )
)

(define-private (calculate-stress-level (time-to-departure uint) (is-international bool))
  (let (
    (time-stress (if (<= time-to-departure u20) u50
                 (if (<= time-to-departure u40) u30
                 (if (<= time-to-departure u120) u15 u5))))
    (international-bonus (if is-international u20 u0))
  )
    (u-min u100 (+ time-stress international-bonus))
  )
)

(define-private (is-critical-timing (current-height uint) (departure-height uint))
  (let ((time-diff (calculate-time-to-departure current-height departure-height)))
    (<= time-diff jam-trigger-window)
  )
)

;; Admin init (call once)
(define-public (init (owner principal))
  (let ((cur (var-get contract-owner)))
    (begin
      (asserts! (is-none cur) (err err-already-initialized))
      (var-set contract-owner (some owner))
      (ok true)
    )
  )
)

;; Register a new flight schedule
(define-public (register-flight (flight-number (string-ascii 10))
                               (departure-height uint)
                               (destination (string-ascii 30))
                               (gate (string-ascii 5))
                               (boarding-height uint))
  (begin
    (unwrap! (require-owner) (err err-owner-only))
    (asserts! (> departure-height u0) (err err-invalid-input))
    (map-set flight-schedules
      { flight-number: flight-number }
      {
        departure-time: departure-height,
        destination: destination,
        gate: gate,
        boarding-time: boarding-height,
        delay-status: false
      }
    )
    (ok true)
  )
)

;; Analyze boarding pass for jam potential
(define-public (analyze-boarding-pass (document-id uint)
                                     (flight-number (string-ascii 10))
                                     (passenger-name (string-ascii 50))
                                     (print-height uint))
  (let (
    (flight-info (unwrap! (map-get? flight-schedules { flight-number: flight-number }) (err err-not-found)))
    (departure-height (get departure-time flight-info))
    (gate (get gate flight-info))
    (time-to-departure (calculate-time-to-departure print-height departure-height))
    (is-international (> (len (get destination flight-info)) u10))
    (stress-level (calculate-stress-level time-to-departure is-international))
    (jam-severity (calculate-jam-severity time-to-departure stress-level))
    (should-jam (is-critical-timing print-height departure-height))
  )
    (begin
      (map-set boarding-passes
        { document-id: document-id }
        {
          flight-number: flight-number,
          departure-time: departure-height,
          passenger-name: passenger-name,
          gate: gate,
          print-attempt-time: print-height,
          jam-triggered: should-jam,
          jam-severity: jam-severity,
          stress-level: stress-level
        }
      )
      (var-set total-boarding-passes (+ (var-get total-boarding-passes) u1))
      (var-set total-jams-triggered (+ (var-get total-jams-triggered) (if should-jam u1 u0)))
      (ok {
        should-jam: should-jam,
        jam-severity: jam-severity,
        stress-level: stress-level,
        time-to-departure: time-to-departure
      })
    )
  )
)

;; Trigger paper jam for specific printer
(define-public (trigger-jam (printer-id uint) (severity uint) (at-height uint))
  (begin
    (unwrap! (require-owner) (err err-owner-only))
    (asserts! (<= severity max-jam-severity) (err err-invalid-input))
    (let ((prev (map-get? printer-status { printer-id: printer-id })))
      (let ((prev-count (match prev p (get jam-count p) u0)))
        (begin
          (map-set printer-status
            { printer-id: printer-id }
            {
              is-jammed: true,
              jam-severity: severity,
              last-jam-height: at-height,
              jam-count: (+ prev-count u1),
              paper-level: u0
            }
          )
          (ok true)
        )
      )
    )
  )
)

;; Clear paper jam (emergency override)
(define-public (clear-jam (printer-id uint) (at-height uint))
  (let ((is-allowed (or (is-ok (require-owner)) (var-get emergency-mode))))
    (begin
      (asserts! is-allowed (err err-owner-only))
      (let ((prev (map-get? printer-status { printer-id: printer-id })))
        (let ((prev-count (match prev p (get jam-count p) u0)))
          (map-set printer-status
            { printer-id: printer-id }
            {
              is-jammed: false,
              jam-severity: u0,
              last-jam-height: at-height,
              jam-count: prev-count,
              paper-level: u100
            }
          )
        )
      )
      (ok true)
    )
  )
)

;; Toggle emergency mode
(define-public (toggle-emergency-mode)
  (begin
    (unwrap! (require-owner) (err err-owner-only))
    (var-set emergency-mode (not (var-get emergency-mode)))
    (ok (var-get emergency-mode))
  )
)

;; Read-only
(define-read-only (get-boarding-pass (document-id uint))
  (map-get? boarding-passes { document-id: document-id })
)

(define-read-only (get-flight-schedule (flight-number (string-ascii 10)))
  (map-get? flight-schedules { flight-number: flight-number })
)

(define-read-only (get-printer-status (printer-id uint))
  (map-get? printer-status { printer-id: printer-id })
)

(define-read-only (get-system-stats)
  {
    total-boarding-passes: (var-get total-boarding-passes),
    total-jams-triggered: (var-get total-jams-triggered),
    emergency-mode: (var-get emergency-mode)
  }
)

(define-read-only (will-trigger-jam (flight-number (string-ascii 10)) (print-height uint))
  (match (map-get? flight-schedules { flight-number: flight-number })
    flight-info (ok (is-critical-timing print-height (get departure-time flight-info)))
    (err err-not-found)
  )
)

(define-read-only (calculate-safe-print-height (flight-number (string-ascii 10)))
  (match (map-get? flight-schedules { flight-number: flight-number })
    flight-info (ok (- (get departure-time flight-info) (+ jam-trigger-window u20))) ;; ~30 blocks before
    (err err-not-found)
  )
)

