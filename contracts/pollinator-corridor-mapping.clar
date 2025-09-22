;; pollinator-corridor-mapping
;; Optimize urban green spaces to create connected pollinator corridors

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-coordinates (err u203))
(define-constant max-zones u5000)
(define-constant optimal-corridor-width u50)

;; data maps
(define-map pollinator-zones
  { zone-id: uint }
  {
    name: (string-ascii 100),
    latitude: int,
    longitude: int,
    area-sqm: uint,
    zone-type: (string-ascii 30),
    native-plants: uint,
    bloom-season: (string-ascii 20),
    manager: principal,
    established-date: uint,
    maintenance-level: (string-ascii 15),
    accessibility: (string-ascii 20)
  }
)

(define-map plant-species
  { species-id: uint }
  {
    common-name: (string-ascii 50),
    scientific-name: (string-ascii 80),
    bloom-start: uint,
    bloom-end: uint,
    native-region: (string-ascii 50),
    pollinator-value: uint,
    water-needs: (string-ascii 10),
    maintenance-level: (string-ascii 10),
    established: bool
  }
)

(define-map corridor-connections
  { corridor-id: uint }
  {
    name: (string-ascii 80),
    start-zone: uint,
    end-zone: uint,
    length-meters: uint,
    width-meters: uint,
    habitat-quality: uint,
    connectivity-score: uint,
    created-by: principal,
    status: (string-ascii 20)
  }
)

(define-data-var next-zone-id uint u1)
(define-data-var next-species-id uint u1)
(define-data-var next-corridor-id uint u1)
(define-data-var total-zones uint u0)
(define-data-var contract-paused bool false)

;; private functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (validate-coordinates (latitude int) (longitude int))
  (and
    (>= latitude -90000000)
    (<= latitude 90000000)
    (>= longitude -180000000)
    (<= longitude 180000000)
  )
)

(define-private (calculate-connectivity-score (length uint) (width uint) (habitat-quality uint))
  (let
    (
      (length-score (if (<= length u100) u20 u40))
      (width-score (if (>= width optimal-corridor-width) u30 u15))
      (habitat-score (/ habitat-quality u1))
    )
    (+ length-score width-score habitat-score)
  )
)

;; public functions
(define-public (register-pollinator-zone (name (string-ascii 100)) (latitude int) (longitude int) (area-sqm uint) (zone-type (string-ascii 30)) (bloom-season (string-ascii 20)))
  (let
    (
      (zone-id (var-get next-zone-id))
      (current-total (var-get total-zones))
    )
    (asserts! (not (var-get contract-paused)) (err u207))
    (asserts! (< current-total max-zones) (err u208))
    (asserts! (validate-coordinates latitude longitude) err-invalid-coordinates)
    (asserts! (> area-sqm u0) (err u209))
    
    (map-set pollinator-zones
      { zone-id: zone-id }
      {
        name: name,
        latitude: latitude,
        longitude: longitude,
        area-sqm: area-sqm,
        zone-type: zone-type,
        native-plants: u0,
        bloom-season: bloom-season,
        manager: tx-sender,
        established-date: stacks-block-height,
        maintenance-level: "regular",
        accessibility: "public"
      }
    )
    
    (var-set next-zone-id (+ zone-id u1))
    (var-set total-zones (+ current-total u1))
    (ok zone-id)
  )
)

(define-public (add-plant-species (common-name (string-ascii 50)) (scientific-name (string-ascii 80)) (bloom-start uint) (bloom-end uint) (native-region (string-ascii 50)) (water-needs (string-ascii 10)))
  (let
    (
      (species-id (var-get next-species-id))
      (bloom-duration (- bloom-end bloom-start))
      (pollinator-value (+ bloom-duration u50))
    )
    (asserts! (not (var-get contract-paused)) (err u207))
    (asserts! (and (>= bloom-start u1) (<= bloom-start u52)) (err u210))
    (asserts! (and (>= bloom-end bloom-start) (<= bloom-end u52)) (err u210))
    
    (map-set plant-species
      { species-id: species-id }
      {
        common-name: common-name,
        scientific-name: scientific-name,
        bloom-start: bloom-start,
        bloom-end: bloom-end,
        native-region: native-region,
        pollinator-value: pollinator-value,
        water-needs: water-needs,
        maintenance-level: "medium",
        established: false
      }
    )
    
    (var-set next-species-id (+ species-id u1))
    (ok species-id)
  )
)

(define-public (create-corridor-connection (name (string-ascii 80)) (start-zone uint) (end-zone uint) (length-meters uint) (width-meters uint) (habitat-quality uint))
  (let
    (
      (corridor-id (var-get next-corridor-id))
      (connectivity-score (calculate-connectivity-score length-meters width-meters habitat-quality))
    )
    (asserts! (not (var-get contract-paused)) (err u207))
    (asserts! (is-some (map-get? pollinator-zones { zone-id: start-zone })) err-not-found)
    (asserts! (is-some (map-get? pollinator-zones { zone-id: end-zone })) err-not-found)
    (asserts! (not (is-eq start-zone end-zone)) (err u212))
    (asserts! (> length-meters u0) (err u213))
    (asserts! (<= habitat-quality u100) (err u214))
    
    (map-set corridor-connections
      { corridor-id: corridor-id }
      {
        name: name,
        start-zone: start-zone,
        end-zone: end-zone,
        length-meters: length-meters,
        width-meters: width-meters,
        habitat-quality: habitat-quality,
        connectivity-score: connectivity-score,
        created-by: tx-sender,
        status: "proposed"
      }
    )
    
    (var-set next-corridor-id (+ corridor-id u1))
    (ok corridor-id)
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
(define-read-only (get-pollinator-zone (zone-id uint))
  (map-get? pollinator-zones { zone-id: zone-id })
)

(define-read-only (get-plant-species (species-id uint))
  (map-get? plant-species { species-id: species-id })
)

(define-read-only (get-corridor-connection (corridor-id uint))
  (map-get? corridor-connections { corridor-id: corridor-id })
)

(define-read-only (get-corridor-stats)
  {
    total-zones: (var-get total-zones),
    next-zone-id: (var-get next-zone-id),
    next-corridor-id: (var-get next-corridor-id),
    next-species-id: (var-get next-species-id),
    contract-paused: (var-get contract-paused)
  }
)