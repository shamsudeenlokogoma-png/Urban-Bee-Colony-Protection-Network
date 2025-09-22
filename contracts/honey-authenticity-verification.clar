;; honey-authenticity-verification
;; Verify honey authenticity and track from hive to consumer

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-not-found (err u301))
(define-constant err-unauthorized (err u302))
(define-constant err-invalid-quantity (err u307))
(define-constant max-batches u10000)
(define-constant min-quality-score u60)

;; data maps
(define-map honey-batches
  { batch-id: uint }
  {
    producer: principal,
    hive-id: uint,
    harvest-date: uint,
    quantity-kg: uint,
    quality-score: uint,
    floral-source: (string-ascii 50),
    processing-method: (string-ascii 30),
    certification-level: (string-ascii 20),
    verified: bool,
    verified-by: (optional principal),
    batch-hash: (buff 32)
  }
)

(define-map quality-tests
  { test-id: uint }
  {
    batch-id: uint,
    test-type: (string-ascii 30),
    test-date: uint,
    moisture-content: uint,
    sugar-profile: (string-ascii 100),
    pollen-analysis: (string-ascii 150),
    laboratory: (string-ascii 50),
    test-result: (string-ascii 20),
    certified-by: principal
  }
)

(define-map producer-certifications
  { producer: principal }
  {
    certification-type: (string-ascii 30),
    issued-date: uint,
    expiry-date: uint,
    certifying-body: (string-ascii 50),
    certificate-number: (string-ascii 30),
    status: (string-ascii 15),
    renewal-count: uint
  }
)

(define-map consumer-purchases
  { purchase-id: uint }
  {
    batch-id: uint,
    consumer: principal,
    quantity-purchased: uint,
    purchase-date: uint,
    price-paid: uint,
    retailer: principal,
    packaging-info: (string-ascii 100)
  }
)

(define-data-var next-batch-id uint u1)
(define-data-var next-test-id uint u1)
(define-data-var next-purchase-id uint u1)
(define-data-var total-batches uint u0)
(define-data-var total-verified-batches uint u0)
(define-data-var contract-paused bool false)

;; private functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-batch-producer (batch-id uint))
  (match (map-get? honey-batches { batch-id: batch-id })
    batch-data (is-eq tx-sender (get producer batch-data))
    false
  )
)

(define-private (validate-quality-score (quality-score uint))
  (and (>= quality-score u0) (<= quality-score u100))
)

(define-private (calculate-batch-hash (producer principal) (hive-id uint) (harvest-date uint) (quantity-kg uint))
  (keccak256 (concat
    (concat (unwrap-panic (to-consensus-buff? producer)) (unwrap-panic (to-consensus-buff? hive-id)))
    (concat (unwrap-panic (to-consensus-buff? harvest-date)) (unwrap-panic (to-consensus-buff? quantity-kg)))
  ))
)

(define-private (is-certified-producer (producer principal))
  (match (map-get? producer-certifications { producer: producer })
    cert-data
    (and
      (is-eq (get status cert-data) "active")
      (> (get expiry-date cert-data) stacks-block-height)
    )
    false
  )
)

;; public functions
(define-public (register-honey-batch (hive-id uint) (quantity-kg uint) (floral-source (string-ascii 50)) (processing-method (string-ascii 30)))
  (let
    (
      (batch-id (var-get next-batch-id))
      (batch-hash (calculate-batch-hash tx-sender hive-id stacks-block-height quantity-kg))
    )
    (asserts! (not (var-get contract-paused)) (err u309))
    (asserts! (< (var-get total-batches) max-batches) (err u310))
    (asserts! (> quantity-kg u0) err-invalid-quantity)
    
    (map-set honey-batches
      { batch-id: batch-id }
      {
        producer: tx-sender,
        hive-id: hive-id,
        harvest-date: stacks-block-height,
        quantity-kg: quantity-kg,
        quality-score: u75,
        floral-source: floral-source,
        processing-method: processing-method,
        certification-level: "standard",
        verified: false,
        verified-by: none,
        batch-hash: batch-hash
      }
    )
    
    (var-set next-batch-id (+ batch-id u1))
    (var-set total-batches (+ (var-get total-batches) u1))
    (ok batch-id)
  )
)

(define-public (conduct-quality-test (batch-id uint) (test-type (string-ascii 30)) (moisture-content uint) (sugar-profile (string-ascii 100)) (pollen-analysis (string-ascii 150)) (laboratory (string-ascii 50)))
  (let
    (
      (test-id (var-get next-test-id))
      (batch-data (unwrap! (map-get? honey-batches { batch-id: batch-id }) err-not-found))
      (test-result (if (and (>= moisture-content u15) (<= moisture-content u20)) "pass" "fail"))
    )
    (asserts! (is-certified-producer tx-sender) (err u311))
    (asserts! (<= moisture-content u25) (err u312))
    
    (map-set quality-tests
      { test-id: test-id }
      {
        batch-id: batch-id,
        test-type: test-type,
        test-date: stacks-block-height,
        moisture-content: moisture-content,
        sugar-profile: sugar-profile,
        pollen-analysis: pollen-analysis,
        laboratory: laboratory,
        test-result: test-result,
        certified-by: tx-sender
      }
    )
    
    (var-set next-test-id (+ test-id u1))
    (ok test-id)
  )
)

(define-public (verify-batch-authenticity (batch-id uint) (quality-score uint))
  (let
    (
      (batch-data (unwrap! (map-get? honey-batches { batch-id: batch-id }) err-not-found))
    )
    (asserts! (is-certified-producer tx-sender) (err u311))
    (asserts! (not (get verified batch-data)) (err u306))
    (asserts! (validate-quality-score quality-score) (err u305))
    (asserts! (>= quality-score min-quality-score) (err u313))
    
    (map-set honey-batches
      { batch-id: batch-id }
      (merge batch-data {
        quality-score: quality-score,
        verified: true,
        verified-by: (some tx-sender)
      })
    )
    
    (var-set total-verified-batches (+ (var-get total-verified-batches) u1))
    (ok true)
  )
)

(define-public (register-producer-certification (certification-type (string-ascii 30)) (expiry-date uint) (certifying-body (string-ascii 50)) (certificate-number (string-ascii 30)))
  (begin
    (asserts! (> expiry-date stacks-block-height) (err u315))
    
    (map-set producer-certifications
      { producer: tx-sender }
      {
        certification-type: certification-type,
        issued-date: stacks-block-height,
        expiry-date: expiry-date,
        certifying-body: certifying-body,
        certificate-number: certificate-number,
        status: "active",
        renewal-count: u0
      }
    )
    (ok true)
  )
)

(define-public (record-consumer-purchase (batch-id uint) (quantity-purchased uint) (price-paid uint) (retailer principal) (packaging-info (string-ascii 100)))
  (let
    (
      (purchase-id (var-get next-purchase-id))
      (batch-data (unwrap! (map-get? honey-batches { batch-id: batch-id }) err-not-found))
    )
    (asserts! (get verified batch-data) (err u316))
    (asserts! (> quantity-purchased u0) err-invalid-quantity)
    (asserts! (<= quantity-purchased (get quantity-kg batch-data)) (err u317))
    
    (map-set consumer-purchases
      { purchase-id: purchase-id }
      {
        batch-id: batch-id,
        consumer: tx-sender,
        quantity-purchased: quantity-purchased,
        purchase-date: stacks-block-height,
        price-paid: price-paid,
        retailer: retailer,
        packaging-info: packaging-info
      }
    )
    
    (var-set next-purchase-id (+ purchase-id u1))
    (ok purchase-id)
  )
)

(define-public (pause-contract)
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (var-set contract-paused true)
    (ok true)
  )
)

(define-public (unpause-contract)
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (var-set contract-paused false)
    (ok true)
  )
)

;; read-only functions
(define-read-only (get-honey-batch (batch-id uint))
  (map-get? honey-batches { batch-id: batch-id })
)

(define-read-only (get-quality-test (test-id uint))
  (map-get? quality-tests { test-id: test-id })
)

(define-read-only (get-producer-certification (producer principal))
  (map-get? producer-certifications { producer: producer })
)

(define-read-only (get-consumer-purchase (purchase-id uint))
  (map-get? consumer-purchases { purchase-id: purchase-id })
)

(define-read-only (get-contract-statistics)
  {
    total-batches: (var-get total-batches),
    total-verified-batches: (var-get total-verified-batches),
    next-batch-id: (var-get next-batch-id),
    next-test-id: (var-get next-test-id),
    contract-paused: (var-get contract-paused)
  }
)