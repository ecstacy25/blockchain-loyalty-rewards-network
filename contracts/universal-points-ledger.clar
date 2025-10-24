;; title: universal-points-ledger
;; version: 1.0.0
;; summary: Core contract managing the loyalty points ecosystem with cross-platform functionality
;; description: Manages creation, transfer, and redemption of loyalty points across multiple merchant networks

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INSUFFICIENT-BALANCE (err u101))
(define-constant ERR-INVALID-AMOUNT (err u102))
(define-constant ERR-USER-NOT-FOUND (err u103))
(define-constant ERR-MERCHANT-NOT-REGISTERED (err u104))
(define-constant ERR-INVALID-RECIPIENT (err u105))
(define-constant ERR-TRANSACTION-FAILED (err u106))
(define-constant ERR-POINT-TYPE-NOT-FOUND (err u107))
(define-constant ERR-CONVERSION-RATE-INVALID (err u108))
(define-constant ERR-ALREADY-EXISTS (err u109))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant POINTS-PRECISION u1000000) ;; 6 decimal places for fractional points
(define-constant MAX-POINT-SUPPLY u1000000000000) ;; Maximum points that can exist
(define-constant MIN-TRANSFER-AMOUNT u1)

;; data vars
(define-data-var total-points-issued uint u0)
(define-data-var total-merchants uint u0)
(define-data-var contract-paused bool false)
(define-data-var admin-fee-rate uint u50) ;; 0.5% fee (50/10000)
(define-data-var transaction-counter uint u0)

;; data maps
;; Point balance tracking for each user
(define-map user-balances principal uint)

;; User registration and profile data
(define-map user-profiles 
  principal 
  {
    registered-at: uint,
    total-earned: uint,
    total-spent: uint,
    merchant-count: uint,
    status: (string-ascii 20)
  }
)

;; Merchant registration and configuration
(define-map registered-merchants 
  principal 
  {
    name: (string-ascii 50),
    registered-at: uint,
    point-rate: uint, ;; Points per STX spent
    conversion-rate: uint, ;; Rate for converting to universal points
    total-issued: uint,
    active: bool
  }
)

;; Transaction history tracking
(define-map transaction-history
  uint ;; transaction-id
  {
    from: principal,
    to: principal,
    amount: uint,
    transaction-type: (string-ascii 20),
    merchant: (optional principal),
    timestamp: uint,
    memo: (optional (string-ascii 100))
  }
)

;; Point type configurations for different merchants
(define-map point-types
  principal ;; merchant
  {
    point-name: (string-ascii 30),
    symbol: (string-ascii 10),
    conversion-rate: uint, ;; Rate to universal points
    min-redeem-amount: uint,
    active: bool
  }
)

;; Exchange rate tracking between different point types
(define-map exchange-rates
  { from-merchant: principal, to-merchant: principal }
  {
    rate: uint,
    last-updated: uint,
    active: bool
  }
)

;; private functions
(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-contract-paused)
  (var-get contract-paused)
)

(define-private (increment-transaction-counter)
  (let ((current-id (var-get transaction-counter)))
    (var-set transaction-counter (+ current-id u1))
    (+ current-id u1)
  )
)

(define-private (calculate-admin-fee (amount uint))
  (/ (* amount (var-get admin-fee-rate)) u10000)
)

(define-private (safe-add (a uint) (b uint))
  (let ((result (+ a b)))
    (if (< result a) ;; Check for overflow
        (err ERR-INVALID-AMOUNT)
        (ok result)
    )
  )
)

(define-private (safe-subtract (a uint) (b uint))
  (if (>= a b)
      (ok (- a b))
      (err ERR-INSUFFICIENT-BALANCE)
  )
)

;; read only functions
(define-read-only (get-user-balance (user principal))
  (default-to u0 (map-get? user-balances user))
)

(define-read-only (get-user-profile (user principal))
  (map-get? user-profiles user)
)

(define-read-only (get-merchant-info (merchant principal))
  (map-get? registered-merchants merchant)
)

(define-read-only (get-transaction (tx-id uint))
  (map-get? transaction-history tx-id)
)

(define-read-only (get-point-type (merchant principal))
  (map-get? point-types merchant)
)

(define-read-only (get-exchange-rate (from-merchant principal) (to-merchant principal))
  (map-get? exchange-rates { from-merchant: from-merchant, to-merchant: to-merchant })
)

(define-read-only (get-total-points-issued)
  (var-get total-points-issued)
)

(define-read-only (get-total-merchants)
  (var-get total-merchants)
)

(define-read-only (get-admin-fee-rate)
  (var-get admin-fee-rate)
)

;; public functions
;; User management
(define-public (register-user)
  (let ((user tx-sender))
    (if (is-some (map-get? user-profiles user))
        (err ERR-ALREADY-EXISTS)
        (begin
          (map-set user-profiles user {
            registered-at: stacks-block-height,
            total-earned: u0,
            total-spent: u0,
            merchant-count: u0,
            status: "active"
          })
          (map-set user-balances user u0)
          (ok true)
        )
    )
  )
)

;; Merchant management
(define-public (register-merchant (name (string-ascii 50)) (point-rate uint) (conversion-rate uint))
  (let ((merchant tx-sender))
    (if (is-some (map-get? registered-merchants merchant))
        (err ERR-ALREADY-EXISTS)
        (if (and (> point-rate u0) (> conversion-rate u0))
            (begin
              (map-set registered-merchants merchant {
                name: name,
                registered-at: stacks-block-height,
                point-rate: point-rate,
                conversion-rate: conversion-rate,
                total-issued: u0,
                active: true
              })
              (var-set total-merchants (+ (var-get total-merchants) u1))
              (ok true)
            )
            (err ERR-INVALID-AMOUNT)
        )
    )
  )
)

;; Core point management functions
(define-public (issue-points (recipient principal) (amount uint) (memo (optional (string-ascii 100))))
  (begin
    (asserts! (not (is-contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (let (
      (merchant tx-sender)
      (merchant-info (unwrap! (map-get? registered-merchants merchant) ERR-MERCHANT-NOT-REGISTERED))
      (current-balance (get-user-balance recipient))
      (tx-id (increment-transaction-counter))
      (new-balance (unwrap! (safe-add current-balance amount) ERR-INVALID-AMOUNT))
    )
      (asserts! (get active merchant-info) ERR-NOT-AUTHORIZED)
      (asserts! (is-some (map-get? user-profiles recipient)) ERR-USER-NOT-FOUND)
      
      ;; Update recipient balance
      (map-set user-balances recipient new-balance)
      
      ;; Update merchant stats
      (map-set registered-merchants merchant
        (merge merchant-info { total-issued: (+ (get total-issued merchant-info) amount) })
      )
      
      ;; Update user profile if it exists
      (match (map-get? user-profiles recipient)
        user-profile
        (map-set user-profiles recipient
          (merge user-profile { total-earned: (+ (get total-earned user-profile) amount) })
        )
        false
      )
      
      ;; Record transaction
      (map-set transaction-history tx-id {
        from: merchant,
        to: recipient,
        amount: amount,
        transaction-type: "issue",
        merchant: (some merchant),
        timestamp: stacks-block-height,
        memo: memo
      })
      
      ;; Update total points issued
      (var-set total-points-issued (+ (var-get total-points-issued) amount))
      
      (ok tx-id)
    )
  )
)

(define-public (transfer-points (recipient principal) (amount uint))
  (begin
    (asserts! (not (is-contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (> amount MIN-TRANSFER-AMOUNT) ERR-INVALID-AMOUNT)
    (asserts! (not (is-eq tx-sender recipient)) ERR-INVALID-RECIPIENT)
    (let (
      (sender tx-sender)
      (sender-balance (get-user-balance sender))
      (recipient-balance (get-user-balance recipient))
      (tx-id (increment-transaction-counter))
      (new-sender-balance (unwrap! (safe-subtract sender-balance amount) ERR-INSUFFICIENT-BALANCE))
      (new-recipient-balance (unwrap! (safe-add recipient-balance amount) ERR-INVALID-AMOUNT))
    )
      (asserts! (>= sender-balance amount) ERR-INSUFFICIENT-BALANCE)
      (asserts! (is-some (map-get? user-profiles recipient)) ERR-USER-NOT-FOUND)
      
      ;; Update balances
      (map-set user-balances sender new-sender-balance)
      (map-set user-balances recipient new-recipient-balance)
      
      ;; Record transaction
      (map-set transaction-history tx-id {
        from: sender,
        to: recipient,
        amount: amount,
        transaction-type: "transfer",
        merchant: none,
        timestamp: stacks-block-height,
        memo: none
      })
      
      (ok tx-id)
    )
  )
)

(define-public (redeem-points (amount uint) (memo (optional (string-ascii 100))))
  (begin
    (asserts! (not (is-contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (let (
      (user tx-sender)
      (current-balance (get-user-balance user))
      (tx-id (increment-transaction-counter))
      (new-balance (unwrap! (safe-subtract current-balance amount) ERR-INSUFFICIENT-BALANCE))
    )
      (asserts! (>= current-balance amount) ERR-INSUFFICIENT-BALANCE)
      
      ;; Update user balance
      (map-set user-balances user new-balance)
      
      ;; Update user profile if it exists
      (match (map-get? user-profiles user)
        user-profile
        (map-set user-profiles user
          (merge user-profile { total-spent: (+ (get total-spent user-profile) amount) })
        )
        false
      )
      
      ;; Record transaction
      (map-set transaction-history tx-id {
        from: user,
        to: CONTRACT-OWNER,
        amount: amount,
        transaction-type: "redeem",
        merchant: none,
        timestamp: stacks-block-height,
        memo: memo
      })
      
      (ok tx-id)
    )
  )
)

(define-public (convert-points (from-merchant principal) (to-merchant principal) (amount uint))
  (begin
    (asserts! (not (is-contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (let (
      (user tx-sender)
      (current-balance (get-user-balance user))
      (exchange-info (unwrap! (map-get? exchange-rates { from-merchant: from-merchant, to-merchant: to-merchant }) ERR-CONVERSION-RATE-INVALID))
      (conversion-amount (/ (* amount (get rate exchange-info)) POINTS-PRECISION))
      (tx-id (increment-transaction-counter))
    )
      (asserts! (>= current-balance amount) ERR-INSUFFICIENT-BALANCE)
      (asserts! (get active exchange-info) ERR-NOT-AUTHORIZED)
      
      ;; Record conversion transaction
      (map-set transaction-history tx-id {
        from: user,
        to: user,
        amount: amount,
        transaction-type: "convert",
        merchant: (some from-merchant),
        timestamp: stacks-block-height,
        memo: (some "Point conversion")
      })
      
      (ok { original-amount: amount, converted-amount: conversion-amount, tx-id: tx-id })
    )
  )
)

;; Administrative functions
(define-public (pause-contract)
  (if (is-contract-owner)
      (begin
        (var-set contract-paused true)
        (ok true)
      )
      (err ERR-NOT-AUTHORIZED)
  )
)

(define-public (resume-contract)
  (if (is-contract-owner)
      (begin
        (var-set contract-paused false)
        (ok true)
      )
      (err ERR-NOT-AUTHORIZED)
  )
)

(define-public (update-admin-fee-rate (new-rate uint))
  (if (and (is-contract-owner) (<= new-rate u1000)) ;; Max 10% fee
      (begin
        (var-set admin-fee-rate new-rate)
        (ok true)
      )
      (err ERR-NOT-AUTHORIZED)
  )
)

(define-public (set-exchange-rate (from-merchant principal) (to-merchant principal) (rate uint))
  (if (is-contract-owner)
      (begin
        (map-set exchange-rates { from-merchant: from-merchant, to-merchant: to-merchant } {
          rate: rate,
          last-updated: stacks-block-height,
          active: true
        })
        (ok true)
      )
      (err ERR-NOT-AUTHORIZED)
  )
)

