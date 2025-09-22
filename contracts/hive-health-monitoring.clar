;; hive-health-monitoring
;; IoT sensors monitoring bee colony health, temperature, and activity levels

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-invalid-hive (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-data (err u104))
(define-constant err-hive-exists (err u105))
(define-constant err-sensor-offline (err u106))
(define-constant max-hives u1000)
(define-constant alert-temp-high u35)
(define-constant alert-temp-low u15)
(define-constant alert-humidity-high u80)
(define-constant alert-humidity-low u40)

;; data maps and vars
(define-map hives
  { hive-id: uint }
  {
    owner: principal,
    location: (string-ascii 100),
    installed-date: uint,
    sensor-status: (string-ascii 20),
    last-maintenance: uint,
    colony-strength: uint,
    queen-present: bool
  }
)

(define-map sensor-readings
  { hive-id: uint, reading-id: uint }
  {
    timestamp: uint,
    temperature: uint,
    humidity: uint,
    weight: uint,
    sound-level: uint,
    vibration: uint,
    activity-score: uint
  }
)

(define-map health-alerts
  { alert-id: uint }
  {
    hive-id: uint,
    alert-type: (string-ascii 50),
    severity: (string-ascii 10),
    message: (string-ascii 200),
    timestamp: uint,
    resolved: bool,
    resolved-by: (optional principal)
  }
)

(define-map hive-permissions
  { hive-id: uint, user: principal }
  { permission-level: (string-ascii 20) }
)

(define-map seasonal-patterns
  { hive-id: uint, season: (string-ascii 10) }
  {
    avg-temperature: uint,
    avg-humidity: uint,
    avg-activity: uint,
    pattern-established: bool
  }
)

(define-data-var next-hive-id uint u1)
(define-data-var next-reading-id uint u1)
(define-data-var next-alert-id uint u1)
(define-data-var total-hives uint u0)
(define-data-var contract-paused bool false)

;; private functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-hive-owner (hive-id uint))
  (match (map-get? hives { hive-id: hive-id })
    hive-data (is-eq tx-sender (get owner hive-data))
    false
  )
)

(define-private (has-permission (hive-id uint) (required-level (string-ascii 20)))
  (or
    (is-hive-owner hive-id)
    (match (map-get? hive-permissions { hive-id: hive-id, user: tx-sender })
      permission-data 
      (or 
        (is-eq (get permission-level permission-data) "admin")
        (is-eq (get permission-level permission-data) required-level)
      )
      false
    )
  )
)

(define-private (validate-sensor-data (temperature uint) (humidity uint) (weight uint) (sound-level uint))
  (and
    (<= temperature u50)
    (<= humidity u100)
    (> weight u0)
    (<= sound-level u100)
  )
)

(define-private (calculate-activity-score (temperature uint) (humidity uint) (sound-level uint) (vibration uint))
  (let
    (
      (temp-factor (if (and (>= temperature u20) (<= temperature u30)) u25 u10))
      (humidity-factor (if (and (>= humidity u50) (<= humidity u70)) u25 u10))
      (sound-factor (if (>= sound-level u30) u25 u5))
      (vibration-factor (if (>= vibration u10) u25 u5))
    )
    (+ temp-factor humidity-factor sound-factor vibration-factor)
  )
)

(define-private (check-health-alerts (hive-id uint) (temperature uint) (humidity uint) (activity-score uint))
  (begin
    (if (or (>= temperature alert-temp-high) (<= temperature alert-temp-low))
      (create-alert hive-id "temperature" "high" "Temperature outside normal range")
      true
    )
    (if (or (>= humidity alert-humidity-high) (<= humidity alert-humidity-low))
      (create-alert hive-id "humidity" "medium" "Humidity levels abnormal")
      true
    )
    (if (<= activity-score u20)
      (create-alert hive-id "activity" "high" "Colony activity critically low")
      true
    )
    true
  )
)

(define-private (create-alert (hive-id uint) (alert-type (string-ascii 50)) (severity (string-ascii 10)) (message (string-ascii 200)))
  (let
    (
      (alert-id (var-get next-alert-id))
    )
    (map-set health-alerts
      { alert-id: alert-id }
      {
        hive-id: hive-id,
        alert-type: alert-type,
        severity: severity,
        message: message,
        timestamp: stacks-block-height,
        resolved: false,
        resolved-by: none
      }
    )
    (var-set next-alert-id (+ alert-id u1))
    (ok alert-id)
  )
)

;; public functions
(define-public (register-hive (location (string-ascii 100)))
  (let
    (
      (hive-id (var-get next-hive-id))
      (current-total (var-get total-hives))
    )
    (asserts! (not (var-get contract-paused)) (err u107))
    (asserts! (< current-total max-hives) (err u108))
    (asserts! (is-none (map-get? hives { hive-id: hive-id })) err-hive-exists)
    
    (map-set hives
      { hive-id: hive-id }
      {
        owner: tx-sender,
        location: location,
        installed-date: stacks-block-height,
        sensor-status: "active",
        last-maintenance: stacks-block-height,
        colony-strength: u50,
        queen-present: true
      }
    )
    
    (var-set next-hive-id (+ hive-id u1))
    (var-set total-hives (+ current-total u1))
    (ok hive-id)
  )
)

(define-public (record-sensor-reading (hive-id uint) (temperature uint) (humidity uint) (weight uint) (sound-level uint) (vibration uint))
  (let
    (
      (reading-id (var-get next-reading-id))
      (activity-score (calculate-activity-score temperature humidity sound-level vibration))
    )
    (asserts! (not (var-get contract-paused)) (err u107))
    (asserts! (is-some (map-get? hives { hive-id: hive-id })) err-not-found)
    (asserts! (has-permission hive-id "write") err-unauthorized)
    (asserts! (validate-sensor-data temperature humidity weight sound-level) err-invalid-data)
    
    (map-set sensor-readings
      { hive-id: hive-id, reading-id: reading-id }
      {
        timestamp: stacks-block-height,
        temperature: temperature,
        humidity: humidity,
        weight: weight,
        sound-level: sound-level,
        vibration: vibration,
        activity-score: activity-score
      }
    )
    
    (check-health-alerts hive-id temperature humidity activity-score)
    (var-set next-reading-id (+ reading-id u1))
    (ok reading-id)
  )
)

(define-public (update-hive-status (hive-id uint) (sensor-status (string-ascii 20)) (colony-strength uint) (queen-present bool))
  (let
    (
      (hive-data (unwrap! (map-get? hives { hive-id: hive-id }) err-not-found))
    )
    (asserts! (has-permission hive-id "write") err-unauthorized)
    (asserts! (<= colony-strength u100) err-invalid-data)
    
    (map-set hives
      { hive-id: hive-id }
      (merge hive-data {
        sensor-status: sensor-status,
        colony-strength: colony-strength,
        queen-present: queen-present,
        last-maintenance: stacks-block-height
      })
    )
    (ok true)
  )
)

(define-public (grant-permission (hive-id uint) (user principal) (permission-level (string-ascii 20)))
  (begin
    (asserts! (is-hive-owner hive-id) err-unauthorized)
    (asserts! (is-some (map-get? hives { hive-id: hive-id })) err-not-found)
    
    (map-set hive-permissions
      { hive-id: hive-id, user: user }
      { permission-level: permission-level }
    )
    (ok true)
  )
)

(define-public (resolve-alert (alert-id uint))
  (let
    (
      (alert-data (unwrap! (map-get? health-alerts { alert-id: alert-id }) err-not-found))
    )
    (asserts! (has-permission (get hive-id alert-data) "write") err-unauthorized)
    (asserts! (not (get resolved alert-data)) (err u109))
    
    (map-set health-alerts
      { alert-id: alert-id }
      (merge alert-data {
        resolved: true,
        resolved-by: (some tx-sender)
      })
    )
    (ok true)
  )
)

(define-public (establish-seasonal-pattern (hive-id uint) (season (string-ascii 10)) (avg-temperature uint) (avg-humidity uint) (avg-activity uint))
  (begin
    (asserts! (has-permission hive-id "admin") err-unauthorized)
    (asserts! (is-some (map-get? hives { hive-id: hive-id })) err-not-found)
    
    (map-set seasonal-patterns
      { hive-id: hive-id, season: season }
      {
        avg-temperature: avg-temperature,
        avg-humidity: avg-humidity,
        avg-activity: avg-activity,
        pattern-established: true
      }
    )
    (ok true)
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
(define-read-only (get-hive-info (hive-id uint))
  (map-get? hives { hive-id: hive-id })
)

(define-read-only (get-sensor-reading (hive-id uint) (reading-id uint))
  (map-get? sensor-readings { hive-id: hive-id, reading-id: reading-id })
)

(define-read-only (get-health-alert (alert-id uint))
  (map-get? health-alerts { alert-id: alert-id })
)

(define-read-only (get-seasonal-pattern (hive-id uint) (season (string-ascii 10)))
  (map-get? seasonal-patterns { hive-id: hive-id, season: season })
)

(define-read-only (get-contract-stats)
  {
    total-hives: (var-get total-hives),
    next-hive-id: (var-get next-hive-id),
    next-reading-id: (var-get next-reading-id),
    next-alert-id: (var-get next-alert-id),
    contract-paused: (var-get contract-paused)
  }
)

