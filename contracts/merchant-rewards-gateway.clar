;; title: merchant-rewards-gateway
;; version: 1.0.0
;; summary: Business integration layer for the loyalty rewards network
;; description: Enables businesses to integrate with the loyalty network, configure reward structures, manage campaigns, and access analytics

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-MERCHANT-NOT-FOUND (err u201))
(define-constant ERR-INVALID-PARAMETERS (err u202))
(define-constant ERR-CAMPAIGN-NOT-FOUND (err u203))
(define-constant ERR-CAMPAIGN-EXPIRED (err u204))
(define-constant ERR-CAMPAIGN-INACTIVE (err u205))
(define-constant ERR-INSUFFICIENT-BUDGET (err u206))
(define-constant ERR-ALREADY-EXISTS (err u207))
(define-constant ERR-INVALID-TIMEFRAME (err u208))
(define-constant ERR-REWARD-LIMIT-EXCEEDED (err u209))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MAX-CAMPAIGN-DURATION u52560) ;; ~1 year in blocks
(define-constant MIN-CAMPAIGN-BUDGET u1000)
(define-constant MAX-REWARD-RATE u10000) ;; Max 100% reward rate
(define-constant ANALYTICS-RETENTION-PERIOD u262800) ;; ~5 years in blocks

;; data vars
(define-data-var total-campaigns uint u0)
(define-data-var total-active-merchants uint u0)
(define-data-var platform-fee-rate uint u250) ;; 2.5% (250/10000)
(define-data-var campaign-counter uint u0)
(define-data-var analytics-counter uint u0)

;; data maps
;; Enhanced merchant business profiles
(define-map merchant-profiles
  principal
  {
    business-name: (string-ascii 100),
    business-type: (string-ascii 50),
    registration-date: uint,
    verification-status: (string-ascii 20),
    contact-email: (string-ascii 100),
    website: (optional (string-ascii 200)),
    total-campaigns: uint,
    active-campaigns: uint,
    total-rewards-issued: uint,
    customer-count: uint,
    average-rating: uint, ;; Out of 1000 (3 decimal places)
    subscription-tier: (string-ascii 20)
  }
)

;; Comprehensive reward structure configurations
(define-map reward-structures
  principal ;; merchant
  {
    base-points-per-stx: uint,
    bonus-multiplier: uint, ;; Multiplier in basis points
    tier-thresholds: { bronze: uint, silver: uint, gold: uint, platinum: uint },
    tier-multipliers: { bronze: uint, silver: uint, gold: uint, platinum: uint },
    special-categories: (list 5 (string-ascii 30)), ;; Product categories with special rates
    category-multipliers: (list 5 uint),
    min-purchase-amount: uint,
    max-points-per-transaction: uint,
    daily-points-limit: uint,
    referral-bonus: uint,
    birthday-bonus: uint,
    active: bool
  }
)

;; Marketing campaign management
(define-map campaigns
  uint ;; campaign-id
  {
    merchant: principal,
    campaign-name: (string-ascii 100),
    campaign-type: (string-ascii 30), ;; "bonus", "cashback", "referral", etc.
    description: (string-ascii 500),
    start-date: uint,
    end-date: uint,
    total-budget: uint,
    spent-budget: uint,
    reward-rate: uint, ;; Percentage in basis points
    target-audience: (string-ascii 100),
    min-purchase-amount: uint,
    max-reward-per-customer: uint,
    total-participants: uint,
    total-rewards-distributed: uint,
    status: (string-ascii 20), ;; "active", "paused", "completed", "cancelled"
    created-at: uint
  }
)

;; Customer analytics and engagement tracking
(define-map customer-analytics
  { merchant: principal, customer: principal }
  {
    first-purchase-date: uint,
    last-purchase-date: uint,
    total-purchases: uint,
    total-spent: uint,
    total-points-earned: uint,
    total-points-redeemed: uint,
    favorite-categories: (list 3 (string-ascii 30)),
    purchase-frequency: uint, ;; Days between purchases
    customer-tier: (string-ascii 20),
    lifetime-value: uint,
    referrals-made: uint,
    campaign-participations: uint,
    last-updated: uint
  }
)

;; Merchant performance analytics
(define-map merchant-analytics
  { merchant: principal, period: uint } ;; period = year-month (YYYYMM)
  {
    total-customers: uint,
    new-customers: uint,
    returning-customers: uint,
    total-transactions: uint,
    total-revenue: uint,
    total-points-issued: uint,
    total-points-redeemed: uint,
    average-transaction-value: uint,
    customer-retention-rate: uint, ;; Percentage in basis points
    campaign-performance: uint, ;; ROI in basis points
    top-categories: (list 3 (string-ascii 30)),
    peak-activity-days: (list 7 uint) ;; Day of week activity levels
  }
)

;; Integration settings and API configurations
(define-map integration-settings
  principal ;; merchant
  {
    api-key-hash: (buff 32),
    webhook-url: (optional (string-ascii 200)),
    integration-type: (string-ascii 50), ;; "rest-api", "webhook", "sdk", etc.
    rate-limit: uint, ;; Requests per hour
    allowed-origins: (list 5 (string-ascii 100)),
    encryption-enabled: bool,
    last-api-call: uint,
    total-api-calls: uint,
    integration-status: (string-ascii 20),
    created-at: uint,
    updated-at: uint
  }
)

;; Campaign participation tracking
(define-map campaign-participants
  { campaign-id: uint, customer: principal }
  {
    participation-date: uint,
    rewards-earned: uint,
    purchases-made: uint,
    total-spent: uint,
    referrals-generated: uint,
    engagement-score: uint, ;; Out of 1000
    completion-status: (string-ascii 20)
  }
)

;; private functions
(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-merchant-registered (merchant principal))
  (is-some (map-get? merchant-profiles merchant))
)

(define-private (increment-campaign-counter)
  (let ((current-id (var-get campaign-counter)))
    (var-set campaign-counter (+ current-id u1))
    (+ current-id u1)
  )
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-rate)) u10000)
)

(define-private (get-current-period)
  ;; Convert block height to YYYYMM format (simplified)
  (+ u202400 (/ stacks-block-height u4380)) ;; Rough monthly approximation
)

(define-private (validate-campaign-dates (start-date uint) (end-date uint))
  (and 
    (> end-date start-date)
    (<= (- end-date start-date) MAX-CAMPAIGN-DURATION)
    (>= start-date stacks-block-height)
  )
)

(define-private (calculate-customer-tier (total-spent uint))
  (if (>= total-spent u100000)
      "platinum"
      (if (>= total-spent u50000)
          "gold"
          (if (>= total-spent u20000)
              "silver"
              "bronze"
          )
      )
  )
)

;; read only functions
(define-read-only (get-merchant-profile (merchant principal))
  (map-get? merchant-profiles merchant)
)

(define-read-only (get-reward-structure (merchant principal))
  (map-get? reward-structures merchant)
)

(define-read-only (get-campaign (campaign-id uint))
  (map-get? campaigns campaign-id)
)

(define-read-only (get-customer-analytics (merchant principal) (customer principal))
  (map-get? customer-analytics { merchant: merchant, customer: customer })
)

(define-read-only (get-merchant-analytics (merchant principal) (period uint))
  (map-get? merchant-analytics { merchant: merchant, period: period })
)

(define-read-only (get-integration-settings (merchant principal))
  (map-get? integration-settings merchant)
)

(define-read-only (get-campaign-participation (campaign-id uint) (customer principal))
  (map-get? campaign-participants { campaign-id: campaign-id, customer: customer })
)

(define-read-only (get-total-campaigns)
  (var-get total-campaigns)
)

(define-read-only (get-total-active-merchants)
  (var-get total-active-merchants)
)

(define-read-only (get-platform-fee-rate)
  (var-get platform-fee-rate)
)

;; public functions
;; Merchant registration and profile management
(define-public (register-merchant 
  (business-name (string-ascii 100))
  (business-type (string-ascii 50))
  (contact-email (string-ascii 100))
  (website (optional (string-ascii 200)))
  )
  (let ((merchant tx-sender))
    (if (is-merchant-registered merchant)
        (err ERR-ALREADY-EXISTS)
        (begin
          (map-set merchant-profiles merchant {
            business-name: business-name,
            business-type: business-type,
            registration-date: stacks-block-height,
            verification-status: "pending",
            contact-email: contact-email,
            website: website,
            total-campaigns: u0,
            active-campaigns: u0,
            total-rewards-issued: u0,
            customer-count: u0,
            average-rating: u0,
            subscription-tier: "basic"
          })
          (var-set total-active-merchants (+ (var-get total-active-merchants) u1))
          (ok true)
        )
    )
  )
)

;; Configure comprehensive reward structures
(define-public (configure-rewards
  (base-points-per-stx uint)
  (bonus-multiplier uint)
  (tier-thresholds { bronze: uint, silver: uint, gold: uint, platinum: uint })
  (tier-multipliers { bronze: uint, silver: uint, gold: uint, platinum: uint })
  (min-purchase-amount uint)
  (max-points-per-transaction uint)
  )
  (let ((merchant tx-sender))
    (if (is-merchant-registered merchant)
        (if (and 
             (> base-points-per-stx u0)
             (<= bonus-multiplier MAX-REWARD-RATE)
             (> max-points-per-transaction u0)
            )
            (begin
              (map-set reward-structures merchant {
                base-points-per-stx: base-points-per-stx,
                bonus-multiplier: bonus-multiplier,
                tier-thresholds: tier-thresholds,
                tier-multipliers: tier-multipliers,
                special-categories: (list),
                category-multipliers: (list),
                min-purchase-amount: min-purchase-amount,
                max-points-per-transaction: max-points-per-transaction,
                daily-points-limit: (* max-points-per-transaction u10),
                referral-bonus: u500, ;; Default 5% bonus
                birthday-bonus: u1000, ;; Default 10% bonus
                active: true
              })
              (ok true)
            )
            (err ERR-INVALID-PARAMETERS)
        )
        (err ERR-MERCHANT-NOT-FOUND)
    )
  )
)

;; Create and manage marketing campaigns
(define-public (create-campaign
  (campaign-name (string-ascii 100))
  (campaign-type (string-ascii 30))
  (description (string-ascii 500))
  (start-date uint)
  (end-date uint)
  (total-budget uint)
  (reward-rate uint)
  (min-purchase-amount uint)
  )
  (let (
    (merchant tx-sender)
    (campaign-id (increment-campaign-counter))
    )
    (if (is-merchant-registered merchant)
        (if (and 
             (validate-campaign-dates start-date end-date)
             (>= total-budget MIN-CAMPAIGN-BUDGET)
             (<= reward-rate MAX-REWARD-RATE)
            )
            (begin
              (map-set campaigns campaign-id {
                merchant: merchant,
                campaign-name: campaign-name,
                campaign-type: campaign-type,
                description: description,
                start-date: start-date,
                end-date: end-date,
                total-budget: total-budget,
                spent-budget: u0,
                reward-rate: reward-rate,
                target-audience: "all",
                min-purchase-amount: min-purchase-amount,
                max-reward-per-customer: (/ total-budget u100), ;; Default max per customer
                total-participants: u0,
                total-rewards-distributed: u0,
                status: "active",
                created-at: stacks-block-height
              })
              
              ;; Update merchant profile
              (match (map-get? merchant-profiles merchant)
                merchant-profile
                (map-set merchant-profiles merchant
                  (merge merchant-profile { 
                    total-campaigns: (+ (get total-campaigns merchant-profile) u1),
                    active-campaigns: (+ (get active-campaigns merchant-profile) u1)
                  })
                )
                false
              )
              
              (var-set total-campaigns (+ (var-get total-campaigns) u1))
              (ok campaign-id)
            )
            (err ERR-INVALID-PARAMETERS)
        )
        (err ERR-MERCHANT-NOT-FOUND)
    )
  )
)

;; Track customer analytics and engagement
(define-public (update-customer-analytics
  (customer principal)
  (purchase-amount uint)
  (points-earned uint)
  (category (string-ascii 30))
  )
  (let (
    (merchant tx-sender)
    (analytics-key { merchant: merchant, customer: customer })
    (current-analytics (map-get? customer-analytics analytics-key))
    )
    (if (is-merchant-registered merchant)
        (match current-analytics
          existing-data
          ;; Update existing analytics
          (let (
            (new-total-spent (+ (get total-spent existing-data) purchase-amount))
            (new-tier (calculate-customer-tier new-total-spent))
            )
            (map-set customer-analytics analytics-key
              (merge existing-data {
                last-purchase-date: stacks-block-height,
                total-purchases: (+ (get total-purchases existing-data) u1),
                total-spent: new-total-spent,
                total-points-earned: (+ (get total-points-earned existing-data) points-earned),
                customer-tier: new-tier,
                last-updated: stacks-block-height
              })
            )
            (ok true)
          )
          ;; Create new analytics record
          (begin
            (map-set customer-analytics analytics-key {
              first-purchase-date: stacks-block-height,
              last-purchase-date: stacks-block-height,
              total-purchases: u1,
              total-spent: purchase-amount,
              total-points-earned: points-earned,
              total-points-redeemed: u0,
              favorite-categories: (list category),
              purchase-frequency: u0,
              customer-tier: (calculate-customer-tier purchase-amount),
              lifetime-value: purchase-amount,
              referrals-made: u0,
              campaign-participations: u0,
              last-updated: stacks-block-height
            })
            (ok true)
          )
        )
        (err ERR-MERCHANT-NOT-FOUND)
    )
  )
)

;; Administrative functions
(define-public (verify-merchant (merchant principal))
  (if (is-contract-owner)
      (match (map-get? merchant-profiles merchant)
        merchant-profile
        (begin
          (map-set merchant-profiles merchant
            (merge merchant-profile { verification-status: "verified" })
          )
          (ok true)
        )
        (err ERR-MERCHANT-NOT-FOUND)
      )
      (err ERR-NOT-AUTHORIZED)
  )
)

(define-public (update-platform-fee-rate (new-rate uint))
  (if (and (is-contract-owner) (<= new-rate u1000)) ;; Max 10% fee
      (begin
        (var-set platform-fee-rate new-rate)
        (ok true)
      )
      (err ERR-NOT-AUTHORIZED)
  )
)

(define-public (pause-campaign (campaign-id uint))
  (match (map-get? campaigns campaign-id)
    campaign-info
    (if (is-eq (get merchant campaign-info) tx-sender)
        (begin
          (map-set campaigns campaign-id
            (merge campaign-info { status: "paused" })
          )
          (ok true)
        )
        (err ERR-NOT-AUTHORIZED)
    )
    (err ERR-CAMPAIGN-NOT-FOUND)
  )
)

