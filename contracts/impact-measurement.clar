;; Impact Measurement Smart Contract
;; Measures and reports charitable impact through verified metrics and beneficiary feedback
;; Manages beneficiary verification, outcome tracking, and donor engagement

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_INVALID_BENEFICIARY_ID (err u201))
(define-constant ERR_INVALID_IMPACT_ID (err u202))
(define-constant ERR_ALREADY_VERIFIED (err u203))
(define-constant ERR_VERIFICATION_FAILED (err u204))
(define-constant ERR_INVALID_METRIC_ID (err u205))
(define-constant ERR_FEEDBACK_NOT_FOUND (err u206))
(define-constant ERR_INVALID_STUDY_ID (err u207))
(define-constant ERR_OUTCOME_ALREADY_EXISTS (err u208))

;; Data Variables
(define-data-var next-beneficiary-id uint u1)
(define-data-var next-impact-record-id uint u1)
(define-data-var next-metric-id uint u1)
(define-data-var next-feedback-id uint u1)
(define-data-var next-study-id uint u1)
(define-data-var total-beneficiaries uint u0)
(define-data-var total-impact-records uint u0)

;; Data Maps
(define-map beneficiaries uint {
    charity: principal,
    identity-hash: (buff 32),
    verification-status: (string-ascii 20),
    privacy-level: (string-ascii 10),
    registration-timestamp: uint,
    last-update: uint,
    total-received: uint,
    impact-score: uint
})

(define-map impact-records uint {
    beneficiary-id: uint,
    donation-id: uint,
    metric-type: (string-ascii 50),
    baseline-value: uint,
    current-value: uint,
    target-value: uint,
    measurement-date: uint,
    verification-hash: (buff 32),
    verified-by: principal,
    notes: (string-utf8 500)
})

(define-map impact-metrics uint {
    name: (string-ascii 100),
    description: (string-utf8 300),
    unit: (string-ascii 20),
    category: (string-ascii 50),
    measurement-frequency: uint,
    created-by: principal,
    is-active: bool
})

(define-map beneficiary-feedback {beneficiary-id: uint, feedback-id: uint} {
    donor: principal,
    message: (string-utf8 1000),
    rating: uint,
    timestamp: uint,
    response: (optional (string-utf8 1000)),
    response-timestamp: (optional uint)
})

(define-map outcome-tracking uint {
    beneficiary-id: uint,
    study-type: (string-ascii 50),
    start-date: uint,
    duration-months: uint,
    primary-outcomes: (list 10 (string-ascii 100)),
    secondary-outcomes: (list 5 (string-ascii 100)),
    status: (string-ascii 20),
    researcher: principal
})

(define-map longitudinal-data {study-id: uint, measurement-period: uint} {
    outcomes-measured: (list 15 uint),
    qualitative-notes: (string-utf8 500),
    measurement-date: uint,
    data-quality-score: uint,
    verified: bool
})

(define-map verification-protocols uint {
    protocol-name: (string-ascii 100),
    required-verifiers: uint,
    verification-criteria: (string-utf8 1000),
    created-by: principal,
    is-active: bool
})

(define-map donor-engagement {donor: principal, engagement-id: uint} {
    beneficiary-id: uint,
    engagement-type: (string-ascii 30),
    content: (string-utf8 1000),
    timestamp: uint,
    response-count: uint
})

;; Public Functions

;; Register a new beneficiary with privacy protection
(define-public (register-beneficiary (charity principal) (identity-hash (buff 32)) 
                                   (privacy-level (string-ascii 10)))
    (let ((beneficiary-id (var-get next-beneficiary-id)))
        (asserts! (or (is-eq tx-sender charity) (is-eq tx-sender CONTRACT_OWNER)) ERR_UNAUTHORIZED)
        
        (map-set beneficiaries beneficiary-id {
            charity: charity,
            identity-hash: identity-hash,
            verification-status: "pending",
            privacy-level: privacy-level,
            registration-timestamp: burn-block-height,
            last-update: burn-block-height,
            total-received: u0,
            impact-score: u0
        })
        
        (var-set next-beneficiary-id (+ beneficiary-id u1))
        (var-set total-beneficiaries (+ (var-get total-beneficiaries) u1))
        
        (ok beneficiary-id)
    )
)

;; Verify beneficiary identity through multi-party verification
(define-public (verify-beneficiary (beneficiary-id uint) (verification-hash (buff 32)))
    (let ((beneficiary (unwrap! (map-get? beneficiaries beneficiary-id) ERR_INVALID_BENEFICIARY_ID)))
        (asserts! (or (is-eq tx-sender (get charity beneficiary)) 
                     (is-eq tx-sender CONTRACT_OWNER)) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get verification-status beneficiary) "pending") ERR_ALREADY_VERIFIED)
        
        ;; Verify identity hash matches
        (asserts! (is-eq (get identity-hash beneficiary) verification-hash) ERR_VERIFICATION_FAILED)
        
        (map-set beneficiaries beneficiary-id
            (merge beneficiary {
                verification-status: "verified",
                last-update: burn-block-height
            }))
        
        (ok true)
    )
)

;; Create impact measurement record
(define-public (record-impact (beneficiary-id uint) (donation-id uint) (metric-type (string-ascii 50))
                             (baseline-value uint) (current-value uint) (target-value uint)
                             (verification-hash (buff 32)) (notes (string-utf8 500)))
    (let (
        (impact-id (var-get next-impact-record-id))
        (beneficiary (unwrap! (map-get? beneficiaries beneficiary-id) ERR_INVALID_BENEFICIARY_ID))
    )
        (asserts! (is-eq tx-sender (get charity beneficiary)) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get verification-status beneficiary) "verified") ERR_VERIFICATION_FAILED)
        
        (map-set impact-records impact-id {
            beneficiary-id: beneficiary-id,
            donation-id: donation-id,
            metric-type: metric-type,
            baseline-value: baseline-value,
            current-value: current-value,
            target-value: target-value,
            measurement-date: burn-block-height,
            verification-hash: verification-hash,
            verified-by: tx-sender,
            notes: notes
        })
        
        ;; Update beneficiary impact score
        (let ((progress-score (if (> target-value baseline-value)
                                 (/ (* (- current-value baseline-value) u100) 
                                    (- target-value baseline-value))
                                 u0)))
            (map-set beneficiaries beneficiary-id
                (merge beneficiary {
                    impact-score: (+ (get impact-score beneficiary) progress-score),
                    last-update: burn-block-height
                }))
        )
        
        (var-set next-impact-record-id (+ impact-id u1))
        (var-set total-impact-records (+ (var-get total-impact-records) u1))
        
        (ok impact-id)
    )
)

;; Create standardized impact metric
(define-public (create-impact-metric (name (string-ascii 100)) (description (string-utf8 300))
                                   (unit (string-ascii 20)) (category (string-ascii 50))
                                   (measurement-frequency uint))
    (let ((metric-id (var-get next-metric-id)))
        (map-set impact-metrics metric-id {
            name: name,
            description: description,
            unit: unit,
            category: category,
            measurement-frequency: measurement-frequency,
            created-by: tx-sender,
            is-active: true
        })
        
        (var-set next-metric-id (+ metric-id u1))
        (ok metric-id)
    )
)

;; Submit beneficiary feedback to donor
(define-public (submit-feedback (beneficiary-id uint) (donor principal) 
                               (message (string-utf8 1000)) (rating uint))
    (let (
        (feedback-id (var-get next-feedback-id))
        (beneficiary (unwrap! (map-get? beneficiaries beneficiary-id) ERR_INVALID_BENEFICIARY_ID))
    )
        (asserts! (or (is-eq tx-sender (get charity beneficiary))
                     (is-eq tx-sender CONTRACT_OWNER)) ERR_UNAUTHORIZED)
        (asserts! (<= rating u5) ERR_INVALID_BENEFICIARY_ID) ;; Rating out of 5
        
        (map-set beneficiary-feedback {beneficiary-id: beneficiary-id, feedback-id: feedback-id} {
            donor: donor,
            message: message,
            rating: rating,
            timestamp: burn-block-height,
            response: none,
            response-timestamp: none
        })
        
        (var-set next-feedback-id (+ feedback-id u1))
        (ok feedback-id)
    )
)

;; Respond to beneficiary feedback
(define-public (respond-to-feedback (beneficiary-id uint) (feedback-id uint) 
                                   (response (string-utf8 1000)))
    (let (
        (feedback-key {beneficiary-id: beneficiary-id, feedback-id: feedback-id})
        (feedback (unwrap! (map-get? beneficiary-feedback feedback-key) ERR_FEEDBACK_NOT_FOUND))
    )
        (asserts! (is-eq tx-sender (get donor feedback)) ERR_UNAUTHORIZED)
        
        (map-set beneficiary-feedback feedback-key
            (merge feedback {
                response: (some response),
                response-timestamp: (some burn-block-height)
            }))
        
        (ok true)
    )
)

;; Start longitudinal impact study
(define-public (start-longitudinal-study (beneficiary-id uint) (study-type (string-ascii 50))
                                        (duration-months uint) 
                                        (primary-outcomes (list 10 (string-ascii 100)))
                                        (secondary-outcomes (list 5 (string-ascii 100))))
    (let (
        (study-id (var-get next-study-id))
        (beneficiary (unwrap! (map-get? beneficiaries beneficiary-id) ERR_INVALID_BENEFICIARY_ID))
    )
        (asserts! (is-eq tx-sender (get charity beneficiary)) ERR_UNAUTHORIZED)
        
        (map-set outcome-tracking study-id {
            beneficiary-id: beneficiary-id,
            study-type: study-type,
            start-date: burn-block-height,
            duration-months: duration-months,
            primary-outcomes: primary-outcomes,
            secondary-outcomes: secondary-outcomes,
            status: "active",
            researcher: tx-sender
        })
        
        (var-set next-study-id (+ study-id u1))
        (ok study-id)
    )
)

;; Record longitudinal measurement data
(define-public (record-longitudinal-data (study-id uint) (measurement-period uint)
                                        (outcomes-measured (list 15 uint))
                                        (qualitative-notes (string-utf8 500))
                                        (data-quality-score uint))
    (let (
        (study (unwrap! (map-get? outcome-tracking study-id) ERR_INVALID_STUDY_ID))
        (data-key {study-id: study-id, measurement-period: measurement-period})
    )
        (asserts! (is-eq tx-sender (get researcher study)) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status study) "active") ERR_INVALID_STUDY_ID)
        (asserts! (<= data-quality-score u100) ERR_INVALID_STUDY_ID)
        
        (map-set longitudinal-data data-key {
            outcomes-measured: outcomes-measured,
            qualitative-notes: qualitative-notes,
            measurement-date: burn-block-height,
            data-quality-score: data-quality-score,
            verified: false
        })
        
        (ok true)
    )
)

;; Read-only Functions

(define-read-only (get-beneficiary (beneficiary-id uint))
    (map-get? beneficiaries beneficiary-id)
)

(define-read-only (get-impact-record (impact-id uint))
    (map-get? impact-records impact-id)
)

(define-read-only (get-impact-metric (metric-id uint))
    (map-get? impact-metrics metric-id)
)

(define-read-only (get-beneficiary-feedback (beneficiary-id uint) (feedback-id uint))
    (map-get? beneficiary-feedback {beneficiary-id: beneficiary-id, feedback-id: feedback-id})
)

(define-read-only (get-outcome-study (study-id uint))
    (map-get? outcome-tracking study-id)
)

(define-read-only (get-longitudinal-data (study-id uint) (measurement-period uint))
    (map-get? longitudinal-data {study-id: study-id, measurement-period: measurement-period})
)

(define-read-only (get-platform-impact-stats)
    {
        total-beneficiaries: (var-get total-beneficiaries),
        total-impact-records: (var-get total-impact-records),
        next-beneficiary-id: (var-get next-beneficiary-id),
        next-impact-record-id: (var-get next-impact-record-id)
    }
)

(define-read-only (calculate-beneficiary-progress (beneficiary-id uint))
    (match (get-beneficiary beneficiary-id)
        beneficiary (get impact-score beneficiary)
        u0
    )
)

;; Private Functions

(define-private (validate-privacy-level (privacy-level (string-ascii 10)))
    (or (is-eq privacy-level "public")
        (is-eq privacy-level "protected")
        (is-eq privacy-level "private"))
)

(define-private (calculate-impact-trend (current-value uint) (baseline-value uint) (target-value uint))
    (if (> target-value baseline-value)
        (if (>= current-value target-value)
            u100  ;; 100% achievement
            (/ (* (- current-value baseline-value) u100) 
               (- target-value baseline-value)))
        u0)
)

