;; Donation Tracking Smart Contract
;; Tracks donations from source to final beneficiary with complete transparency
;; Manages fund allocation, milestone releases, and spending verification

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INVALID_AMOUNT (err u101))
(define-constant ERR_INSUFFICIENT_FUNDS (err u102))
(define-constant ERR_INVALID_DONATION_ID (err u103))
(define-constant ERR_MILESTONE_NOT_FOUND (err u104))
(define-constant ERR_MILESTONE_ALREADY_RELEASED (err u105))
(define-constant ERR_INVALID_CHARITY (err u106))
(define-constant ERR_DONATION_ALREADY_EXISTS (err u107))

;; Data Variables
(define-data-var next-donation-id uint u1)
(define-data-var total-donations uint u0)
(define-data-var total-funds-released uint u0)
(define-data-var platform-fee-percentage uint u250) ;; 2.5% in basis points

;; Data Maps
(define-map donations uint {
    donor: principal,
    charity: principal,
    amount: uint,
    currency: (string-ascii 10),
    timestamp: uint,
    description: (string-utf8 500),
    milestones-total: uint,
    milestones-completed: uint,
    total-released: uint,
    status: (string-ascii 20)
})

(define-map donation-milestones {donation-id: uint, milestone-id: uint} {
    description: (string-utf8 300),
    target-amount: uint,
    released: bool,
    verification-hash: (optional (buff 32)),
    timestamp: uint
})

(define-map charity-balances principal uint)
(define-map donor-total-donations principal uint)
(define-map charity-total-received principal uint)

(define-map fund-allocations {donation-id: uint, allocation-id: uint} {
    category: (string-ascii 50),
    amount: uint,
    spent: uint,
    description: (string-utf8 200)
})

(define-map spending-records uint {
    donation-id: uint,
    allocation-id: uint,
    amount: uint,
    recipient: principal,
    description: (string-utf8 300),
    verification-hash: (buff 32),
    timestamp: uint,
    approved-by: principal
})

;; Public Functions

;; Create a new donation with milestone structure
(define-public (create-donation (charity principal) (amount uint) (currency (string-ascii 10)) 
                              (description (string-utf8 500)) (milestone-count uint))
    (let ((donation-id (var-get next-donation-id)))
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (asserts! (> milestone-count u0) ERR_INVALID_AMOUNT)
        (asserts! (is-none (map-get? donations donation-id)) ERR_DONATION_ALREADY_EXISTS)
        
        ;; Transfer funds to contract
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        
        ;; Create donation record
        (map-set donations donation-id {
            donor: tx-sender,
            charity: charity,
            amount: amount,
            currency: currency,
            timestamp: burn-block-height,
            description: description,
            milestones-total: milestone-count,
            milestones-completed: u0,
            total-released: u0,
            status: "active"
        })
        
        ;; Update balances and counters
        (map-set charity-balances charity 
            (+ (default-to u0 (map-get? charity-balances charity)) amount))
        (map-set donor-total-donations tx-sender
            (+ (default-to u0 (map-get? donor-total-donations tx-sender)) amount))
        (var-set total-donations (+ (var-get total-donations) amount))
        (var-set next-donation-id (+ donation-id u1))
        
        (ok donation-id)
    )
)

;; Create milestone for a donation
(define-public (create-milestone (donation-id uint) (milestone-id uint) 
                               (description (string-utf8 300)) (target-amount uint))
    (let ((donation (unwrap! (map-get? donations donation-id) ERR_INVALID_DONATION_ID)))
        (asserts! (or (is-eq tx-sender (get donor donation)) 
                     (is-eq tx-sender (get charity donation))
                     (is-eq tx-sender CONTRACT_OWNER)) ERR_UNAUTHORIZED)
        (asserts! (> target-amount u0) ERR_INVALID_AMOUNT)
        
        (map-set donation-milestones {donation-id: donation-id, milestone-id: milestone-id} {
            description: description,
            target-amount: target-amount,
            released: false,
            verification-hash: none,
            timestamp: burn-block-height
        })
        
        (ok true)
    )
)

;; Release funds for completed milestone
(define-public (release-milestone-funds (donation-id uint) (milestone-id uint) 
                                       (verification-hash (buff 32)))
    (let (
        (donation (unwrap! (map-get? donations donation-id) ERR_INVALID_DONATION_ID))
        (milestone-key {donation-id: donation-id, milestone-id: milestone-id})
        (milestone (unwrap! (map-get? donation-milestones milestone-key) ERR_MILESTONE_NOT_FOUND))
    )
        (asserts! (or (is-eq tx-sender (get charity donation))
                     (is-eq tx-sender CONTRACT_OWNER)) ERR_UNAUTHORIZED)
        (asserts! (not (get released milestone)) ERR_MILESTONE_ALREADY_RELEASED)
        (asserts! (<= (get target-amount milestone) 
                     (- (get amount donation) (get total-released donation))) ERR_INSUFFICIENT_FUNDS)
        
        ;; Calculate platform fee
        (let ((release-amount (get target-amount milestone))
              (platform-fee (/ (* release-amount (var-get platform-fee-percentage)) u10000))
              (charity-amount (- release-amount platform-fee)))
            
            ;; Transfer funds to charity
            (try! (as-contract (stx-transfer? charity-amount tx-sender (get charity donation))))
            
            ;; Update milestone as released
            (map-set donation-milestones milestone-key
                (merge milestone {
                    released: true,
                    verification-hash: (some verification-hash),
                    timestamp: burn-block-height
                }))
            
            ;; Update donation totals
            (map-set donations donation-id
                (merge donation {
                    milestones-completed: (+ (get milestones-completed donation) u1),
                    total-released: (+ (get total-released donation) release-amount)
                }))
            
            ;; Update global counters
            (map-set charity-total-received (get charity donation)
                (+ (default-to u0 (map-get? charity-total-received (get charity donation))) charity-amount))
            (var-set total-funds-released (+ (var-get total-funds-released) release-amount))
            
            (ok charity-amount)
        )
    )
)

;; Create fund allocation for transparency
(define-public (create-fund-allocation (donation-id uint) (allocation-id uint) 
                                     (category (string-ascii 50)) (amount uint) 
                                     (description (string-utf8 200)))
    (let ((donation (unwrap! (map-get? donations donation-id) ERR_INVALID_DONATION_ID)))
        (asserts! (is-eq tx-sender (get charity donation)) ERR_UNAUTHORIZED)
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        
        (map-set fund-allocations {donation-id: donation-id, allocation-id: allocation-id} {
            category: category,
            amount: amount,
            spent: u0,
            description: description
        })
        
        (ok true)
    )
)

;; Record spending from fund allocation
(define-public (record-spending (donation-id uint) (allocation-id uint) (amount uint)
                               (recipient principal) (description (string-utf8 300))
                               (verification-hash (buff 32)))
    (let (
        (donation (unwrap! (map-get? donations donation-id) ERR_INVALID_DONATION_ID))
        (allocation-key {donation-id: donation-id, allocation-id: allocation-id})
        (allocation (unwrap! (map-get? fund-allocations allocation-key) ERR_INVALID_DONATION_ID))
        (spending-id (+ (var-get next-donation-id) u1000000)) ;; Offset to avoid collision
    )
        (asserts! (is-eq tx-sender (get charity donation)) ERR_UNAUTHORIZED)
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (asserts! (<= (+ (get spent allocation) amount) (get amount allocation)) ERR_INSUFFICIENT_FUNDS)
        
        ;; Record spending
        (map-set spending-records spending-id {
            donation-id: donation-id,
            allocation-id: allocation-id,
            amount: amount,
            recipient: recipient,
            description: description,
            verification-hash: verification-hash,
            timestamp: burn-block-height,
            approved-by: tx-sender
        })
        
        ;; Update allocation spent amount
        (map-set fund-allocations allocation-key
            (merge allocation {
                spent: (+ (get spent allocation) amount)
            }))
        
        (ok spending-id)
    )
)

;; Read-only Functions

(define-read-only (get-donation (donation-id uint))
    (map-get? donations donation-id)
)

(define-read-only (get-milestone (donation-id uint) (milestone-id uint))
    (map-get? donation-milestones {donation-id: donation-id, milestone-id: milestone-id})
)

(define-read-only (get-charity-balance (charity principal))
    (default-to u0 (map-get? charity-balances charity))
)

(define-read-only (get-donor-total (donor principal))
    (default-to u0 (map-get? donor-total-donations donor))
)

(define-read-only (get-charity-total-received (charity principal))
    (default-to u0 (map-get? charity-total-received charity))
)

(define-read-only (get-platform-stats)
    {
        total-donations: (var-get total-donations),
        total-funds-released: (var-get total-funds-released),
        platform-fee-percentage: (var-get platform-fee-percentage),
        next-donation-id: (var-get next-donation-id)
    }
)

(define-read-only (get-fund-allocation (donation-id uint) (allocation-id uint))
    (map-get? fund-allocations {donation-id: donation-id, allocation-id: allocation-id})
)

(define-read-only (get-spending-record (spending-id uint))
    (map-get? spending-records spending-id)
)

;; Private Functions

(define-private (calculate-remaining-funds (donation-id uint))
    (match (get-donation donation-id)
        donation (- (get amount donation) (get total-released donation))
        u0
    )
)

