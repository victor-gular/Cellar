;; Cellar - Wine Authentication and Vintage Verification
;; Tamper-proof records from vineyard to glass
;; Each bottle is registered as a unique on-chain asset with full provenance history.

;; ============================================================
;; Constants
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-OWNER              (err u100))
(define-constant ERR-NOT-AUTHORIZED         (err u101))
(define-constant ERR-BOTTLE-NOT-FOUND       (err u102))
(define-constant ERR-BOTTLE-EXISTS          (err u103))
(define-constant ERR-INVALID-VINTAGE        (err u104))
(define-constant ERR-INVALID-QUANTITY       (err u105))
(define-constant ERR-ALREADY-CERTIFIED      (err u106))
(define-constant ERR-NOT-CURRENT-CUSTODIAN  (err u107))
(define-constant ERR-BOTTLE-CONSUMED        (err u108))
(define-constant ERR-CERTIFIER-EXISTS       (err u109))
(define-constant ERR-CERTIFIER-NOT-FOUND    (err u110))
(define-constant ERR-INVALID-SCORE          (err u111))
(define-constant ERR-INVALID-STRING         (err u112))
(define-constant ERR-TRANSFER-TO-SELF       (err u113))

;; Custody event types
(define-constant CUSTODY-VINEYARD   u1)
(define-constant CUSTODY-NEGOCIANT  u2)
(define-constant CUSTODY-RETAILER   u3)
(define-constant CUSTODY-CONSUMER   u4)
(define-constant CUSTODY-AUCTION    u5)
(define-constant CUSTODY-STORAGE    u6)

;; Bottle status
(define-constant STATUS-ACTIVE    u1)
(define-constant STATUS-CONSUMED  u2)
(define-constant STATUS-LOST      u3)

;; Maximum provenance chain entries per bottle
(define-constant MAX-PROVENANCE-ENTRIES u50)

;; ============================================================
;; Data Variables
;; ============================================================

(define-data-var next-bottle-id uint u1)
(define-data-var total-bottles-registered uint u0)
(define-data-var total-certifications uint u0)
(define-data-var total-transfers uint u0)

;; ============================================================
;; Data Maps
;; ============================================================

;; Core bottle record
(define-map bottles
  { bottle-id: uint }
  {
    ;; Identity
    vineyard-name:       (string-ascii 80),
    region:              (string-ascii 60),
    appellation:         (string-ascii 60),
    grape-variety:       (string-ascii 80),
    vintage-year:        uint,
    ;; Production
    producer:            principal,
    batch-code:          (string-ascii 40),
    bottle-size-ml:      uint,
    total-in-batch:      uint,
    serial-number:       (string-ascii 40),
    ;; State
    status:              uint,
    current-custodian:   principal,
    registered-at-block: uint,
    ;; Optional tasting notes set by producer
    producer-notes:      (string-ascii 200)
  }
)

;; Authorised certifiers (e.g. sommeliers, labs, trade bodies)
(define-map certifiers
  { certifier: principal }
  {
    name:              (string-ascii 80),
    accreditation:     (string-ascii 80),
    added-at-block:    uint,
    active:            bool
  }
)

;; Certification records issued by certifiers for a bottle
(define-map certifications
  { bottle-id: uint, certifier: principal }
  {
    certified-at-block: uint,
    score:              uint,   ;; 0-100
    method:             (string-ascii 60),
    notes:              (string-ascii 200),
    passed:             bool
  }
)

;; Provenance / custody chain - indexed by (bottle-id, entry-index)
(define-map provenance
  { bottle-id: uint, entry-index: uint }
  {
    custodian:            principal,
    custody-type:         uint,
    location:             (string-ascii 80),
    transferred-at-block: uint,
    notes:                (string-ascii 120)
  }
)

;; Track how many provenance entries exist per bottle
(define-map provenance-count
  { bottle-id: uint }
  { count: uint }
)

;; Allow producers to register themselves (managed by contract owner)
(define-map producers
  { producer: principal }
  {
    name:                (string-ascii 80),
    country:             (string-ascii 40),
    registered-at-block: uint,
    active:              bool
  }
)

;; ============================================================
;; Private Helpers
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-registered-producer (addr principal))
  (match (map-get? producers { producer: addr })
    record (get active record)
    false
  )
)

(define-private (is-active-certifier (addr principal))
  (match (map-get? certifiers { certifier: addr })
    record (get active record)
    false
  )
)

(define-private (bottle-exists (bottle-id uint))
  (is-some (map-get? bottles { bottle-id: bottle-id }))
)

(define-private (get-provenance-count (bottle-id uint))
  (default-to u0
    (get count (map-get? provenance-count { bottle-id: bottle-id }))
  )
)

(define-private (append-provenance-entry
    (bottle-id    uint)
    (custodian    principal)
    (custody-type uint)
    (location     (string-ascii 80))
    (notes        (string-ascii 120)))
  (let ((idx (get-provenance-count bottle-id)))
    (if (< idx MAX-PROVENANCE-ENTRIES)
      (begin
        (map-set provenance
          { bottle-id: bottle-id, entry-index: idx }
          {
            custodian:            custodian,
            custody-type:         custody-type,
            location:             location,
            transferred-at-block: stacks-block-height,
            notes:                notes
          }
        )
        (map-set provenance-count
          { bottle-id: bottle-id }
          { count: (+ idx u1) }
        )
        true
      )
      false
    )
  )
)

;; ============================================================
;; Producer Management (contract owner only)
;; ============================================================

(define-public (register-producer
    (producer principal)
    (name     (string-ascii 80))
    (country  (string-ascii 40)))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-OWNER)
    (asserts! (> (len name) u0)    ERR-INVALID-STRING)
    (asserts! (> (len country) u0) ERR-INVALID-STRING)
    (map-set producers
      { producer: producer }
      {
        name:                name,
        country:             country,
        registered-at-block: stacks-block-height,
        active:              true
      }
    )
    (ok producer)
  )
)

(define-public (deactivate-producer (producer principal))
  (begin
    (asserts! (is-contract-owner)               ERR-NOT-OWNER)
    (asserts! (is-registered-producer producer) ERR-NOT-AUTHORIZED)
    (map-set producers
      { producer: producer }
      (merge (unwrap-panic (map-get? producers { producer: producer }))
             { active: false })
    )
    (ok true)
  )
)

;; ============================================================
;; Certifier Management (contract owner only)
;; ============================================================

(define-public (add-certifier
    (certifier     principal)
    (name          (string-ascii 80))
    (accreditation (string-ascii 80)))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-OWNER)
    (asserts! (is-none (map-get? certifiers { certifier: certifier })) ERR-CERTIFIER-EXISTS)
    (asserts! (> (len name) u0) ERR-INVALID-STRING)
    (map-set certifiers
      { certifier: certifier }
      {
        name:           name,
        accreditation:  accreditation,
        added-at-block: stacks-block-height,
        active:         true
      }
    )
    (ok certifier)
  )
)

(define-public (revoke-certifier (certifier principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-OWNER)
    (asserts! (is-some (map-get? certifiers { certifier: certifier })) ERR-CERTIFIER-NOT-FOUND)
    (map-set certifiers
      { certifier: certifier }
      (merge (unwrap-panic (map-get? certifiers { certifier: certifier }))
             { active: false })
    )
    (ok true)
  )
)

;; ============================================================
;; Bottle Registration (registered producers only)
;; ============================================================

(define-public (register-bottle
    (vineyard-name    (string-ascii 80))
    (region           (string-ascii 60))
    (appellation      (string-ascii 60))
    (grape-variety    (string-ascii 80))
    (vintage-year     uint)
    (batch-code       (string-ascii 40))
    (bottle-size-ml   uint)
    (total-in-batch   uint)
    (serial-number    (string-ascii 40))
    (producer-notes   (string-ascii 200))
    (initial-location (string-ascii 80)))
  (let ((bottle-id (var-get next-bottle-id)))
    (asserts! (is-registered-producer tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> (len vineyard-name) u0)  ERR-INVALID-STRING)
    (asserts! (> (len serial-number) u0)  ERR-INVALID-STRING)
    (asserts! (> (len batch-code) u0)     ERR-INVALID-STRING)
    ;; Vintage year sanity: must be between 1800 and 2100
    (asserts! (and (>= vintage-year u1800) (<= vintage-year u2100)) ERR-INVALID-VINTAGE)
    (asserts! (> bottle-size-ml u0)  ERR-INVALID-QUANTITY)
    (asserts! (> total-in-batch u0)  ERR-INVALID-QUANTITY)

    (map-set bottles
      { bottle-id: bottle-id }
      {
        vineyard-name:       vineyard-name,
        region:              region,
        appellation:         appellation,
        grape-variety:       grape-variety,
        vintage-year:        vintage-year,
        producer:            tx-sender,
        batch-code:          batch-code,
        bottle-size-ml:      bottle-size-ml,
        total-in-batch:      total-in-batch,
        serial-number:       serial-number,
        status:              STATUS-ACTIVE,
        current-custodian:   tx-sender,
        registered-at-block: stacks-block-height,
        producer-notes:      producer-notes
      }
    )

    ;; Write the first provenance entry (vineyard origin)
    (append-provenance-entry
      bottle-id
      tx-sender
      CUSTODY-VINEYARD
      initial-location
      "Initial registration by producer"
    )

    (var-set next-bottle-id (+ bottle-id u1))
    (var-set total-bottles-registered (+ (var-get total-bottles-registered) u1))
    (ok bottle-id)
  )
)

;; ============================================================
;; Certification (active certifiers only)
;; ============================================================

(define-public (certify-bottle
    (bottle-id uint)
    (score     uint)
    (method    (string-ascii 60))
    (notes     (string-ascii 200))
    (passed    bool))
  (begin
    (asserts! (is-active-certifier tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (bottle-exists bottle-id)        ERR-BOTTLE-NOT-FOUND)
    (asserts! (<= score u100)                  ERR-INVALID-SCORE)
    (asserts! (> (len method) u0)              ERR-INVALID-STRING)
    ;; One certification per (bottle, certifier) pair
    (asserts!
      (is-none (map-get? certifications { bottle-id: bottle-id, certifier: tx-sender }))
      ERR-ALREADY-CERTIFIED
    )
    ;; Bottle must still be active
    (asserts!
      (is-eq
        (get status (unwrap-panic (map-get? bottles { bottle-id: bottle-id })))
        STATUS-ACTIVE
      )
      ERR-BOTTLE-CONSUMED
    )

    (map-set certifications
      { bottle-id: bottle-id, certifier: tx-sender }
      {
        certified-at-block: stacks-block-height,
        score:              score,
        method:             method,
        notes:              notes,
        passed:             passed
      }
    )
    (var-set total-certifications (+ (var-get total-certifications) u1))
    (ok true)
  )
)

;; ============================================================
;; Custody Transfer (current custodian only)
;; ============================================================

(define-public (transfer-custody
    (bottle-id     uint)
    (new-custodian principal)
    (custody-type  uint)
    (location      (string-ascii 80))
    (notes         (string-ascii 120)))
  (let ((bottle (unwrap! (map-get? bottles { bottle-id: bottle-id }) ERR-BOTTLE-NOT-FOUND)))
    (asserts! (is-eq (get current-custodian bottle) tx-sender) ERR-NOT-CURRENT-CUSTODIAN)
    (asserts! (is-eq (get status bottle) STATUS-ACTIVE)        ERR-BOTTLE-CONSUMED)
    (asserts! (not (is-eq new-custodian tx-sender))            ERR-TRANSFER-TO-SELF)
    (asserts! (> (len location) u0)                            ERR-INVALID-STRING)
    (asserts!
      (or
        (is-eq custody-type CUSTODY-VINEYARD)
        (is-eq custody-type CUSTODY-NEGOCIANT)
        (is-eq custody-type CUSTODY-RETAILER)
        (is-eq custody-type CUSTODY-CONSUMER)
        (is-eq custody-type CUSTODY-AUCTION)
        (is-eq custody-type CUSTODY-STORAGE)
      )
      ERR-INVALID-QUANTITY
    )

    ;; Update current custodian on the bottle record
    (map-set bottles
      { bottle-id: bottle-id }
      (merge bottle { current-custodian: new-custodian })
    )

    ;; Append a provenance entry for the incoming custodian
    (append-provenance-entry bottle-id new-custodian custody-type location notes)

    (var-set total-transfers (+ (var-get total-transfers) u1))
    (ok true)
  )
)

;; ============================================================
;; Bottle Status Updates (current custodian only)
;; ============================================================

;; Mark a bottle as consumed (opened/drunk) - irreversible
(define-public (mark-consumed (bottle-id uint) (notes (string-ascii 120)))
  (let ((bottle (unwrap! (map-get? bottles { bottle-id: bottle-id }) ERR-BOTTLE-NOT-FOUND)))
    (asserts! (is-eq (get current-custodian bottle) tx-sender) ERR-NOT-CURRENT-CUSTODIAN)
    (asserts! (is-eq (get status bottle) STATUS-ACTIVE)        ERR-BOTTLE-CONSUMED)

    (map-set bottles
      { bottle-id: bottle-id }
      (merge bottle { status: STATUS-CONSUMED })
    )
    (append-provenance-entry bottle-id tx-sender CUSTODY-CONSUMER "" notes)
    (ok true)
  )
)

;; Mark a bottle as lost (theft, breakage, etc.) - irreversible
(define-public (mark-lost (bottle-id uint) (notes (string-ascii 120)))
  (let ((bottle (unwrap! (map-get? bottles { bottle-id: bottle-id }) ERR-BOTTLE-NOT-FOUND)))
    (asserts! (is-eq (get current-custodian bottle) tx-sender) ERR-NOT-CURRENT-CUSTODIAN)
    (asserts! (is-eq (get status bottle) STATUS-ACTIVE)        ERR-BOTTLE-CONSUMED)

    (map-set bottles
      { bottle-id: bottle-id }
      (merge bottle { status: STATUS-LOST })
    )
    (append-provenance-entry bottle-id tx-sender CUSTODY-STORAGE "" notes)
    (ok true)
  )
)

;; Producers may update their tasting / production notes at any time
(define-public (update-producer-notes (bottle-id uint) (new-notes (string-ascii 200)))
  (let ((bottle (unwrap! (map-get? bottles { bottle-id: bottle-id }) ERR-BOTTLE-NOT-FOUND)))
    (asserts! (is-eq (get producer bottle) tx-sender) ERR-NOT-AUTHORIZED)
    (map-set bottles
      { bottle-id: bottle-id }
      (merge bottle { producer-notes: new-notes })
    )
    (ok true)
  )
)

;; ============================================================
;; Read-only Queries
;; ============================================================

(define-read-only (get-bottle (bottle-id uint))
  (map-get? bottles { bottle-id: bottle-id })
)

(define-read-only (get-producer-info (producer principal))
  (map-get? producers { producer: producer })
)

(define-read-only (get-certifier-info (certifier principal))
  (map-get? certifiers { certifier: certifier })
)

(define-read-only (get-certification (bottle-id uint) (certifier principal))
  (map-get? certifications { bottle-id: bottle-id, certifier: certifier })
)

(define-read-only (get-provenance-entry (bottle-id uint) (entry-index uint))
  (map-get? provenance { bottle-id: bottle-id, entry-index: entry-index })
)

(define-read-only (get-provenance-length (bottle-id uint))
  (get-provenance-count bottle-id)
)

(define-read-only (get-bottle-status (bottle-id uint))
  (match (map-get? bottles { bottle-id: bottle-id })
    bottle (ok (get status bottle))
    ERR-BOTTLE-NOT-FOUND
  )
)

(define-read-only (get-current-custodian (bottle-id uint))
  (match (map-get? bottles { bottle-id: bottle-id })
    bottle (ok (get current-custodian bottle))
    ERR-BOTTLE-NOT-FOUND
  )
)

;; Returns true when the bottle exists and is still active (not consumed/lost)
(define-read-only (is-bottle-active (bottle-id uint))
  (match (map-get? bottles { bottle-id: bottle-id })
    bottle (ok (is-eq (get status bottle) STATUS-ACTIVE))
    ERR-BOTTLE-NOT-FOUND
  )
)

;; Aggregate contract statistics
(define-read-only (get-contract-stats)
  {
    total-bottles:        (var-get total-bottles-registered),
    total-certifications: (var-get total-certifications),
    total-transfers:      (var-get total-transfers),
    next-bottle-id:       (var-get next-bottle-id)
  }
)

(define-read-only (get-contract-owner)
  CONTRACT-OWNER
)
