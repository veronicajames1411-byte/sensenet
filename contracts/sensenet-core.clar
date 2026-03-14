;; SenseNet Core Smart Contract
;; Blockchain-powered IoT sensor network for smart city energy efficiency

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-sensor-exists (err u102))
(define-constant err-sensor-not-found (err u103))
(define-constant err-invalid-sensor-type (err u104))
(define-constant err-sensor-inactive (err u105))
(define-constant err-invalid-coordinates (err u106))
(define-constant err-invalid-reading (err u107))
(define-constant err-admin-exists (err u108))
(define-constant err-admin-not-found (err u109))
(define-constant err-empty-sensor-id (err u110))
(define-constant err-invalid-status (err u111))

;; Data Variables
(define-data-var total-sensors uint u0)
(define-data-var total-readings uint u0)
(define-data-var active-sensors uint u0)
(define-data-var energy-sensor-count uint u0)
(define-data-var air-quality-sensor-count uint u0)
(define-data-var traffic-sensor-count uint u0)
(define-data-var water-sensor-count uint u0)
(define-data-var temperature-sensor-count uint u0)

;; Data Maps
(define-map sensors
  { sensor-id: (string-ascii 64) }
  {
    sensor-type: (string-ascii 20),
    latitude: int,
    longitude: int,
    owner: principal,
    active: bool,
    registered-at: uint,
    last-reading-at: uint
  }
)

(define-map sensor-readings
  { sensor-id: (string-ascii 64), reading-id: uint }
  {
    value: uint,
    timestamp: uint,
    validated: bool,
    submitter: principal
  }
)

(define-map sensor-reading-counts
  { sensor-id: (string-ascii 64) }
  { count: uint }
)

(define-map city-administrators
  { admin: principal }
  { 
    authorized: bool,
    authorized-at: uint,
    authorized-by: principal
  }
)

;; Private Functions

(define-private (is-valid-sensor-type (sensor-type (string-ascii 20)))
  (or 
    (is-eq sensor-type "energy")
    (is-eq sensor-type "air-quality")
    (is-eq sensor-type "traffic")
    (is-eq sensor-type "water")
    (is-eq sensor-type "temperature")
  )
)

(define-private (is-valid-coordinates (latitude int) (longitude int))
  (and
    (and (>= latitude -900000) (<= latitude 900000))
    (and (>= longitude -1800000) (<= longitude 1800000))
  )
)

(define-private (increment-sensor-type-count (sensor-type (string-ascii 20)))
  (begin
    (if (is-eq sensor-type "energy")
      (var-set energy-sensor-count (+ (var-get energy-sensor-count) u1))
      true
    )
    (if (is-eq sensor-type "air-quality")
      (var-set air-quality-sensor-count (+ (var-get air-quality-sensor-count) u1))
      true
    )
    (if (is-eq sensor-type "traffic")
      (var-set traffic-sensor-count (+ (var-get traffic-sensor-count) u1))
      true
    )
    (if (is-eq sensor-type "water")
      (var-set water-sensor-count (+ (var-get water-sensor-count) u1))
      true
    )
    (if (is-eq sensor-type "temperature")
      (var-set temperature-sensor-count (+ (var-get temperature-sensor-count) u1))
      true
    )
    true
  )
)

(define-private (is-sensor-owner (sensor-id (string-ascii 64)) (caller principal))
  (match (map-get? sensors { sensor-id: sensor-id })
    sensor-data (is-eq (get owner sensor-data) caller)
    false
  )
)

(define-private (is-city-admin (caller principal))
  (match (map-get? city-administrators { admin: caller })
    admin-data (get authorized admin-data)
    false
  )
)

;; Public Functions - Administrative

(define-public (register-city-admin (admin principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? city-administrators { admin: admin })) err-admin-exists)
    (map-set city-administrators
      { admin: admin }
      {
        authorized: true,
        authorized-at: stacks-block-height,
        authorized-by: tx-sender
      }
    )
    (ok true)
  )
)

(define-public (revoke-city-admin (admin principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-some (map-get? city-administrators { admin: admin })) err-admin-not-found)
    (map-delete city-administrators { admin: admin })
    (ok true)
  )
)

(define-public (update-sensor-status (sensor-id (string-ascii 64)) (new-status bool))
  (let
    (
      (sensor-data (unwrap! (map-get? sensors { sensor-id: sensor-id }) err-sensor-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-city-admin tx-sender)) err-not-authorized)
    (map-set sensors
      { sensor-id: sensor-id }
      (merge sensor-data { active: new-status })
    )
    (if new-status
      (var-set active-sensors (+ (var-get active-sensors) u1))
      (var-set active-sensors (- (var-get active-sensors) u1))
    )
    (ok true)
  )
)

;; Public Functions - Sensor Management

(define-public (register-sensor 
    (sensor-id (string-ascii 64))
    (sensor-type (string-ascii 20))
    (latitude int)
    (longitude int)
  )
  (begin
    (asserts! (> (len sensor-id) u0) err-empty-sensor-id)
    (asserts! (is-none (map-get? sensors { sensor-id: sensor-id })) err-sensor-exists)
    (asserts! (is-valid-sensor-type sensor-type) err-invalid-sensor-type)
    (asserts! (is-valid-coordinates latitude longitude) err-invalid-coordinates)
    
    (map-set sensors
      { sensor-id: sensor-id }
      {
        sensor-type: sensor-type,
        latitude: latitude,
        longitude: longitude,
        owner: tx-sender,
        active: true,
        registered-at: stacks-block-height,
        last-reading-at: u0
      }
    )
    
    (map-set sensor-reading-counts
      { sensor-id: sensor-id }
      { count: u0 }
    )
    
    (var-set total-sensors (+ (var-get total-sensors) u1))
    (var-set active-sensors (+ (var-get active-sensors) u1))
    (increment-sensor-type-count sensor-type)
    
    (ok true)
  )
)

(define-public (submit-reading
    (sensor-id (string-ascii 64))
    (value uint)
    (validated bool)
  )
  (let
    (
      (sensor-data (unwrap! (map-get? sensors { sensor-id: sensor-id }) err-sensor-not-found))
      (reading-count-data (unwrap! (map-get? sensor-reading-counts { sensor-id: sensor-id }) err-sensor-not-found))
      (current-count (get count reading-count-data))
    )
    (asserts! (get active sensor-data) err-sensor-inactive)
    (asserts! (is-sensor-owner sensor-id tx-sender) err-not-authorized)
    
    (map-set sensor-readings
      { sensor-id: sensor-id, reading-id: current-count }
      {
        value: value,
        timestamp: stacks-block-height,
        validated: validated,
        submitter: tx-sender
      }
    )
    
    (map-set sensor-reading-counts
      { sensor-id: sensor-id }
      { count: (+ current-count u1) }
    )
    
    (map-set sensors
      { sensor-id: sensor-id }
      (merge sensor-data { last-reading-at: stacks-block-height })
    )
    
    (var-set total-readings (+ (var-get total-readings) u1))
    
    (ok true)
  )
)

;; Read-Only Functions - Sensor Information

(define-read-only (get-sensor-info (sensor-id (string-ascii 64)))
  (ok (map-get? sensors { sensor-id: sensor-id }))
)

(define-read-only (get-sensor-reading 
    (sensor-id (string-ascii 64))
    (reading-id uint)
  )
  (ok (map-get? sensor-readings { sensor-id: sensor-id, reading-id: reading-id }))
)

(define-read-only (get-reading-count (sensor-id (string-ascii 64)))
  (ok (map-get? sensor-reading-counts { sensor-id: sensor-id }))
)

(define-read-only (is-sensor-active (sensor-id (string-ascii 64)))
  (match (map-get? sensors { sensor-id: sensor-id })
    sensor-data (ok (get active sensor-data))
    err-sensor-not-found
  )
)

(define-read-only (get-sensor-owner (sensor-id (string-ascii 64)))
  (match (map-get? sensors { sensor-id: sensor-id })
    sensor-data (ok (get owner sensor-data))
    err-sensor-not-found
  )
)

(define-read-only (get-sensor-type (sensor-id (string-ascii 64)))
  (match (map-get? sensors { sensor-id: sensor-id })
    sensor-data (ok (get sensor-type sensor-data))
    err-sensor-not-found
  )
)

(define-read-only (get-sensor-location (sensor-id (string-ascii 64)))
  (match (map-get? sensors { sensor-id: sensor-id })
    sensor-data (ok { 
      latitude: (get latitude sensor-data),
      longitude: (get longitude sensor-data)
    })
    err-sensor-not-found
  )
)

;; Read-Only Functions - Network Statistics

(define-read-only (get-network-statistics)
  (ok {
    total-sensors: (var-get total-sensors),
    active-sensors: (var-get active-sensors),
    total-readings: (var-get total-readings),
    energy-sensors: (var-get energy-sensor-count),
    air-quality-sensors: (var-get air-quality-sensor-count),
    traffic-sensors: (var-get traffic-sensor-count),
    water-sensors: (var-get water-sensor-count),
    temperature-sensors: (var-get temperature-sensor-count)
  })
)

(define-read-only (get-sensor-type-count (sensor-type (string-ascii 20)))
  (if (is-eq sensor-type "energy")
    (ok (var-get energy-sensor-count))
    (if (is-eq sensor-type "air-quality")
      (ok (var-get air-quality-sensor-count))
      (if (is-eq sensor-type "traffic")
        (ok (var-get traffic-sensor-count))
        (if (is-eq sensor-type "water")
          (ok (var-get water-sensor-count))
          (if (is-eq sensor-type "temperature")
            (ok (var-get temperature-sensor-count))
            err-invalid-sensor-type
          )
        )
      )
    )
  )
)

;; Read-Only Functions - Authorization

(define-read-only (is-admin (admin principal))
  (ok (is-city-admin admin))
)

(define-read-only (get-admin-info (admin principal))
  (ok (map-get? city-administrators { admin: admin }))
)

(define-read-only (get-contract-owner)
  (ok contract-owner)
)

;; Read-Only Functions - Validation Helpers

(define-read-only (validate-sensor-type (sensor-type (string-ascii 20)))
  (ok (is-valid-sensor-type sensor-type))
)

(define-read-only (validate-coordinates (latitude int) (longitude int))
  (ok (is-valid-coordinates latitude longitude))
)

;; title: sensenet-core
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

