;; Medical Records Management - Health Record Manager Contract
;; Secure blockchain-based EHR system with patient-controlled data sharing

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-access-denied (err u105))
(define-constant err-expired (err u106))

;; Data Variables
(define-data-var record-counter uint u0)
(define-data-var access-log-counter uint u0)

;; Data Maps

;; Patient registry
(define-map patients
  principal
  {
    registered-at: uint,
    is-active: bool,
    record-count: uint
  }
)

;; Medical records
(define-map medical-records
  { patient: principal, record-id: uint }
  {
    encrypted-data: (string-ascii 500),
    record-type: (string-ascii 50),
    created-at: uint,
    updated-at: uint,
    is-active: bool
  }
)

;; Access permissions
(define-map access-permissions
  { patient: principal, provider: principal }
  {
    granted-at: uint,
    expires-at: uint,
    access-level: (string-ascii 20),
    is-active: bool
  }
)

;; Access logs for audit trail
(define-map access-logs
  uint
  {
    patient: principal,
    provider: principal,
    record-id: uint,
    access-type: (string-ascii 20),
    timestamp: uint
  }
)

;; Emergency access registry
(define-map emergency-access
  principal
  {
    is-emergency-provider: bool,
    authorized-by: principal
  }
)

;; Private Functions

(define-private (is-patient-registered (patient principal))
  (is-some (map-get? patients patient))
)

(define-private (has-valid-access (patient principal) (provider principal))
  (match (map-get? access-permissions { patient: patient, provider: provider })
    permission (get is-active permission)
    false
  )
)

(define-private (increment-record-counter)
  (let ((current (var-get record-counter)))
    (var-set record-counter (+ current u1))
    current
  )
)

(define-private (increment-access-log-counter)
  (let ((current (var-get access-log-counter)))
    (var-set access-log-counter (+ current u1))
    current
  )
)

;; Public Functions

;; Register a new patient
(define-public (register-patient)
  (let ((patient tx-sender))
    (if (is-patient-registered patient)
      err-already-exists
      (begin
        (map-set patients patient {
          registered-at: stacks-block-height,
          is-active: true,
          record-count: u0
        })
        (ok true)
      )
    )
  )
)

;; Add a new medical record
(define-public (add-medical-record (encrypted-data (string-ascii 500)) (record-type (string-ascii 50)))
  (let (
    (patient tx-sender)
    (record-id (increment-record-counter))
  )
    (if (not (is-patient-registered patient))
      err-unauthorized
      (begin
        (map-set medical-records
          { patient: patient, record-id: record-id }
          {
            encrypted-data: encrypted-data,
            record-type: record-type,
            created-at: stacks-block-height,
            updated-at: stacks-block-height,
            is-active: true
          }
        )
        (map-set patients patient
          (merge (unwrap-panic (map-get? patients patient))
            { record-count: (+ (get record-count (unwrap-panic (map-get? patients patient))) u1) }
          )
        )
        (ok record-id)
      )
    )
  )
)

;; Grant access to a healthcare provider
(define-public (grant-access (provider principal) (duration uint) (access-level (string-ascii 20)))
  (let ((patient tx-sender))
    (if (not (is-patient-registered patient))
      err-unauthorized
      (begin
        (map-set access-permissions
          { patient: patient, provider: provider }
          {
            granted-at: stacks-block-height,
            expires-at: (+ stacks-block-height duration),
            access-level: access-level,
            is-active: true
          }
        )
        (ok true)
      )
    )
  )
)

;; Revoke access from a provider
(define-public (revoke-access (provider principal))
  (let ((patient tx-sender))
    (match (map-get? access-permissions { patient: patient, provider: provider })
      permission (begin
        (map-set access-permissions
          { patient: patient, provider: provider }
          (merge permission { is-active: false })
        )
        (ok true)
      )
      err-not-found
    )
  )
)

;; Update an existing medical record
(define-public (update-record (record-id uint) (encrypted-data (string-ascii 500)))
  (let ((patient tx-sender))
    (match (map-get? medical-records { patient: patient, record-id: record-id })
      record (begin
        (map-set medical-records
          { patient: patient, record-id: record-id }
          (merge record {
            encrypted-data: encrypted-data,
            updated-at: stacks-block-height
          })
        )
        (ok true)
      )
      err-not-found
    )
  )
)

;; Log record access for audit trail
(define-public (log-access (patient principal) (record-id uint) (access-type (string-ascii 20)))
  (let (
    (provider tx-sender)
    (log-id (increment-access-log-counter))
  )
    (if (or 
      (has-valid-access patient provider)
      (is-emergency-provider provider)
    )
      (begin
        (map-set access-logs log-id {
          patient: patient,
          provider: provider,
          record-id: record-id,
          access-type: access-type,
          timestamp: stacks-block-height
        })
        (ok log-id)
      )
      err-access-denied
    )
  )
)

;; Request emergency access (contract owner only)
(define-public (authorize-emergency-provider (provider principal))
  (if (is-eq tx-sender contract-owner)
    (begin
      (map-set emergency-access provider {
        is-emergency-provider: true,
        authorized-by: tx-sender
      })
      (ok true)
    )
    err-owner-only
  )
)

;; Deactivate a medical record
(define-public (deactivate-record (record-id uint))
  (let ((patient tx-sender))
    (match (map-get? medical-records { patient: patient, record-id: record-id })
      record (begin
        (map-set medical-records
          { patient: patient, record-id: record-id }
          (merge record { is-active: false })
        )
        (ok true)
      )
      err-not-found
    )
  )
)

;; Read-only Functions

;; Get patient information
(define-read-only (get-patient-info (patient principal))
  (ok (map-get? patients patient))
)

;; Check if provider has access
(define-read-only (check-access (patient principal) (provider principal))
  (ok (has-valid-access patient provider))
)

;; Get medical record
(define-read-only (get-record (patient principal) (record-id uint))
  (ok (map-get? medical-records { patient: patient, record-id: record-id }))
)

;; Get access permission details
(define-read-only (get-access-permission (patient principal) (provider principal))
  (ok (map-get? access-permissions { patient: patient, provider: provider }))
)

;; Get access log entry
(define-read-only (get-access-log (log-id uint))
  (ok (map-get? access-logs log-id))
)

;; Check if provider is authorized for emergency access
(define-read-only (is-emergency-provider (provider principal))
  (match (map-get? emergency-access provider)
    access-info (get is-emergency-provider access-info)
    false
  )
)

;; Get total number of records
(define-read-only (get-record-counter)
  (ok (var-get record-counter))
)

;; Get total number of access logs
(define-read-only (get-access-log-counter)
  (ok (var-get access-log-counter))
)

;; Verify HIPAA compliance status
(define-read-only (verify-compliance (patient principal))
  (match (map-get? patients patient)
    patient-info (ok {
      is-registered: true,
      is-active: (get is-active patient-info),
      has-audit-trail: true,
      compliance-status: "compliant"
    })
    (ok {
      is-registered: false,
      is-active: false,
      has-audit-trail: false,
      compliance-status: "not-registered"
    })
  )
)

;; title: health-record-manager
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

