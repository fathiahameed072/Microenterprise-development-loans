;; Microenterprise Loan Manager
;; Processes loan applications, assesses business viability, disburses funds,
;; coordinates mentorship, and tracks business outcomes

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-data (err u103))
(define-constant err-not-officer (err u104))
(define-constant err-already-disbursed (err u105))

;; Status constants
(define-constant application-pending u1)
(define-constant application-approved u2)
(define-constant application-rejected u3)
(define-constant loan-disbursed u4)
(define-constant loan-active u5)
(define-constant loan-repaid u6)

;; Data Variables
(define-data-var application-nonce uint u0)
(define-data-var mentor-nonce uint u0)
(define-data-var mentorship-nonce uint u0)
(define-data-var outcome-nonce uint u0)

;; Loan Applications
(define-map applications
  { application-id: uint }
  {
    applicant: principal,
    business-name: (string-ascii 100),
    business-type: (string-ascii 100),
    loan-amount: uint,
    business-plan: (string-ascii 500),
    status: uint,
    assessed-by: (optional principal),
    disbursed-amount: uint,
    disbursed-at: (optional uint),
    created-at: uint
  }
)

;; Business Assessments
(define-map assessments
  { application-id: uint }
  {
    viability-score: uint,
    credit-score: uint,
    approved-amount: uint,
    assessment-notes: (string-ascii 300),
    assessed-by: principal,
    assessed-at: uint
  }
)

;; Mentors Registry
(define-map mentors
  { mentor-id: uint }
  {
    mentor: principal,
    name: (string-ascii 100),
    expertise: (string-ascii 100),
    businesses-mentored: uint,
    is-active: bool,
    registered-at: uint
  }
)

;; Mentorship Assignments
(define-map mentorships
  { mentorship-id: uint }
  {
    application-id: uint,
    mentor-id: uint,
    entrepreneur: principal,
    started-at: uint,
    completed: bool,
    progress-notes: (string-ascii 300)
  }
)

;; Business Outcomes
(define-map outcomes
  { outcome-id: uint }
  {
    application-id: uint,
    entrepreneur: principal,
    revenue-generated: uint,
    jobs-created: uint,
    loan-repayment-status: uint,
    business-operational: bool,
    recorded-by: principal,
    recorded-at: uint
  }
)

;; Loan Officer Authorization
(define-map loan-officers
  { officer: principal }
  { authorized: bool, role: (string-ascii 50), authorized-at: uint }
)

;; Mentor Authorization
(define-map mentor-principals
  { mentor: principal }
  { mentor-id: uint, authorized: bool }
)

;; Public Functions

;; Authorize a loan officer
(define-public (authorize-officer (officer principal) (role (string-ascii 50)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set loan-officers
      { officer: officer }
      { authorized: true, role: role, authorized-at: block-height }
    )
    (ok true)
  )
)

;; Submit loan application
(define-public (submit-application
  (business-name (string-ascii 100))
  (business-type (string-ascii 100))
  (loan-amount uint)
  (business-plan (string-ascii 500)))
  (let
    ((application-id (+ (var-get application-nonce) u1)))
    (asserts! (> loan-amount u0) err-invalid-data)
    (map-set applications
      { application-id: application-id }
      {
        applicant: tx-sender,
        business-name: business-name,
        business-type: business-type,
        loan-amount: loan-amount,
        business-plan: business-plan,
        status: application-pending,
        assessed-by: none,
        disbursed-amount: u0,
        disbursed-at: none,
        created-at: block-height
      }
    )
    (var-set application-nonce application-id)
    (ok application-id)
  )
)

;; Assess application
(define-public (assess-application
  (application-id uint)
  (viability-score uint)
  (credit-score uint)
  (approved-amount uint)
  (notes (string-ascii 300))
  (approved bool))
  (let
    ((application (unwrap! (map-get? applications { application-id: application-id }) err-not-found)))
    (asserts! (is-officer tx-sender) err-not-officer)
    (asserts! (is-eq (get status application) application-pending) err-invalid-data)
    (asserts! (<= viability-score u100) err-invalid-data)
    (asserts! (<= credit-score u100) err-invalid-data)
    
    (map-set assessments
      { application-id: application-id }
      {
        viability-score: viability-score,
        credit-score: credit-score,
        approved-amount: approved-amount,
        assessment-notes: notes,
        assessed-by: tx-sender,
        assessed-at: block-height
      }
    )
    
    (map-set applications
      { application-id: application-id }
      (merge application {
        status: (if approved application-approved application-rejected),
        assessed-by: (some tx-sender)
      })
    )
    
    (ok true)
  )
)

;; Disburse loan
(define-public (disburse-loan (application-id uint))
  (let
    (
      (application (unwrap! (map-get? applications { application-id: application-id }) err-not-found))
      (assessment (unwrap! (map-get? assessments { application-id: application-id }) err-not-found))
    )
    (asserts! (is-officer tx-sender) err-not-officer)
    (asserts! (is-eq (get status application) application-approved) err-invalid-data)
    (asserts! (is-eq (get disbursed-amount application) u0) err-already-disbursed)
    
    (map-set applications
      { application-id: application-id }
      (merge application {
        status: loan-disbursed,
        disbursed-amount: (get approved-amount assessment),
        disbursed-at: (some block-height)
      })
    )
    
    (ok (get approved-amount assessment))
  )
)

;; Register as mentor
(define-public (register-mentor
  (name (string-ascii 100))
  (expertise (string-ascii 100)))
  (let
    ((mentor-id (+ (var-get mentor-nonce) u1)))
    (asserts! (is-none (map-get? mentor-principals { mentor: tx-sender })) err-unauthorized)
    (map-set mentors
      { mentor-id: mentor-id }
      {
        mentor: tx-sender,
        name: name,
        expertise: expertise,
        businesses-mentored: u0,
        is-active: true,
        registered-at: block-height
      }
    )
    (map-set mentor-principals
      { mentor: tx-sender }
      { mentor-id: mentor-id, authorized: true }
    )
    (var-set mentor-nonce mentor-id)
    (ok mentor-id)
  )
)

;; Assign mentor
(define-public (assign-mentor
  (application-id uint)
  (mentor-id uint))
  (let
    (
      (mentorship-id (+ (var-get mentorship-nonce) u1))
      (application (unwrap! (map-get? applications { application-id: application-id }) err-not-found))
      (mentor (unwrap! (map-get? mentors { mentor-id: mentor-id }) err-not-found))
    )
    (asserts! (is-officer tx-sender) err-not-officer)
    (asserts! (is-eq (get status application) loan-disbursed) err-invalid-data)
    (asserts! (get is-active mentor) err-invalid-data)
    
    (map-set mentorships
      { mentorship-id: mentorship-id }
      {
        application-id: application-id,
        mentor-id: mentor-id,
        entrepreneur: (get applicant application),
        started-at: block-height,
        completed: false,
        progress-notes: ""
      }
    )
    
    (map-set mentors
      { mentor-id: mentor-id }
      (merge mentor { businesses-mentored: (+ (get businesses-mentored mentor) u1) })
    )
    
    (var-set mentorship-nonce mentorship-id)
    (ok mentorship-id)
  )
)

;; Record business outcome
(define-public (record-outcome
  (application-id uint)
  (revenue uint)
  (jobs uint)
  (repayment-status uint)
  (operational bool))
  (let
    (
      (outcome-id (+ (var-get outcome-nonce) u1))
      (application (unwrap! (map-get? applications { application-id: application-id }) err-not-found))
    )
    (asserts! (is-officer tx-sender) err-not-officer)
    (asserts! (is-eq (get status application) loan-disbursed) err-invalid-data)
    
    (map-set outcomes
      { outcome-id: outcome-id }
      {
        application-id: application-id,
        entrepreneur: (get applicant application),
        revenue-generated: revenue,
        jobs-created: jobs,
        loan-repayment-status: repayment-status,
        business-operational: operational,
        recorded-by: tx-sender,
        recorded-at: block-height
      }
    )
    
    (var-set outcome-nonce outcome-id)
    (ok outcome-id)
  )
)

;; Read-Only Functions

(define-read-only (is-officer (user principal))
  (default-to false (get authorized (map-get? loan-officers { officer: user })))
)

(define-read-only (is-mentor (user principal))
  (is-some (map-get? mentor-principals { mentor: user }))
)

(define-read-only (get-application (application-id uint))
  (map-get? applications { application-id: application-id })
)

(define-read-only (get-assessment (application-id uint))
  (map-get? assessments { application-id: application-id })
)

(define-read-only (get-mentor (mentor-id uint))
  (map-get? mentors { mentor-id: mentor-id })
)

(define-read-only (get-mentorship (mentorship-id uint))
  (map-get? mentorships { mentorship-id: mentorship-id })
)

(define-read-only (get-outcome (outcome-id uint))
  (map-get? outcomes { outcome-id: outcome-id })
)

(define-read-only (get-nonces)
  (ok {
    application-nonce: (var-get application-nonce),
    mentor-nonce: (var-get mentor-nonce),
    mentorship-nonce: (var-get mentorship-nonce),
    outcome-nonce: (var-get outcome-nonce)
  })
)

