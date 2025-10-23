;; Skill Credential Manager Contract
;; Manages talent pool with verified credentials, profiles, project matching, and payments

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-not-available (err u105))
(define-constant err-invalid-status (err u106))
(define-constant err-insufficient-funds (err u107))

;; Skill levels
(define-constant level-beginner u1)
(define-constant level-intermediate u2)
(define-constant level-advanced u3)
(define-constant level-expert u4)
(define-constant level-master u5)

;; Project status
(define-constant project-open u1)
(define-constant project-matched u2)
(define-constant project-in-progress u3)
(define-constant project-completed u4)
(define-constant project-cancelled u5)

;; Performance ratings
(define-constant rating-poor u1)
(define-constant rating-fair u2)
(define-constant rating-good u3)
(define-constant rating-excellent u4)
(define-constant rating-outstanding u5)

;; Data Variables
(define-data-var credential-nonce uint u0)
(define-data-var profile-nonce uint u0)
(define-data-var project-nonce uint u0)
(define-data-var performance-nonce uint u0)
(define-data-var payment-nonce uint u0)

;; Authorized credential issuers
(define-map authorized-issuers
  { issuer: principal }
  { authorized: bool, issued-count: uint }
)

;; Skill Credentials
(define-map credentials
  { credential-id: uint }
  {
    talent: principal,
    skill-name: (string-ascii 100),
    skill-level: uint,
    issuer: principal,
    verification-data: (string-ascii 300),
    issued-at: uint,
    expires-at: (optional uint),
    valid: bool
  }
)

;; Talent Profiles
(define-map profiles
  { talent: principal }
  {
    profile-id: uint,
    title: (string-ascii 100),
    bio: (string-ascii 500),
    available: bool,
    hourly-rate: uint,
    total-projects: uint,
    avg-rating: uint,
    created-at: uint,
    updated-at: uint
  }
)

;; Talent credentials index
(define-map talent-credentials
  { talent: principal, index: uint }
  { credential-id: uint }
)

(define-map talent-credential-count
  { talent: principal }
  { count: uint }
)

;; Projects
(define-map projects
  { project-id: uint }
  {
    client: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    required-skills: (string-ascii 200),
    budget: uint,
    duration-days: uint,
    status: uint,
    matched-talent: (optional principal),
    created-at: uint,
    started-at: (optional uint),
    completed-at: (optional uint)
  }
)

;; Performance records
(define-map performance-records
  { record-id: uint }
  {
    project-id: uint,
    talent: principal,
    client: principal,
    rating: uint,
    feedback: (string-ascii 500),
    on-time: bool,
    on-budget: bool,
    would-rehire: bool,
    recorded-at: uint
  }
)

;; Payments
(define-map payments
  { payment-id: uint }
  {
    project-id: uint,
    from: principal,
    to: principal,
    amount: uint,
    milestone: (string-ascii 100),
    released: bool,
    released-at: (optional uint)
  }
)

;; Payment escrows
(define-map escrows
  { project-id: uint }
  {
    total-amount: uint,
    released-amount: uint,
    client: principal,
    talent: principal
  }
)

;; Read-only functions

(define-read-only (get-credential (credential-id uint))
  (map-get? credentials { credential-id: credential-id })
)

(define-read-only (get-profile (talent principal))
  (map-get? profiles { talent: talent })
)

(define-read-only (get-project (project-id uint))
  (map-get? projects { project-id: project-id })
)

(define-read-only (get-performance-record (record-id uint))
  (map-get? performance-records { record-id: record-id })
)

(define-read-only (get-payment (payment-id uint))
  (map-get? payments { payment-id: payment-id })
)

(define-read-only (get-escrow (project-id uint))
  (map-get? escrows { project-id: project-id })
)

(define-read-only (is-authorized-issuer (issuer principal))
  (default-to false (get authorized (map-get? authorized-issuers { issuer: issuer })))
)

(define-read-only (get-talent-credential-count (talent principal))
  (default-to u0 (get count (map-get? talent-credential-count { talent: talent })))
)

;; Public functions

;; Authorize credential issuer (contract owner only)
(define-public (authorize-issuer (issuer principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-issuers
      { issuer: issuer }
      { authorized: true, issued-count: u0 }
    )
    (ok true)
  )
)

;; Issue skill credential
(define-public (issue-credential
    (talent principal)
    (skill-name (string-ascii 100))
    (skill-level uint)
    (verification-data (string-ascii 300))
    (expires-at (optional uint))
  )
  (let
    (
      (new-credential-id (+ (var-get credential-nonce) u1))
      (issuer-data (unwrap! (map-get? authorized-issuers { issuer: tx-sender }) err-unauthorized))
    )
    (asserts! (get authorized issuer-data) err-unauthorized)
    (asserts! (and (>= skill-level level-beginner) (<= skill-level level-master)) err-invalid-input)
    
    ;; Create credential
    (map-set credentials
      { credential-id: new-credential-id }
      {
        talent: talent,
        skill-name: skill-name,
        skill-level: skill-level,
        issuer: tx-sender,
        verification-data: verification-data,
        issued-at: block-height,
        expires-at: expires-at,
        valid: true
      }
    )
    
    ;; Index credential by talent
    (let
      (
        (talent-count (default-to { count: u0 } (map-get? talent-credential-count { talent: talent })))
      )
      (map-set talent-credentials
        { talent: talent, index: (get count talent-count) }
        { credential-id: new-credential-id }
      )
      (map-set talent-credential-count
        { talent: talent }
        { count: (+ (get count talent-count) u1) }
      )
    )
    
    ;; Update issuer stats
    (map-set authorized-issuers
      { issuer: tx-sender }
      { authorized: true, issued-count: (+ (get issued-count issuer-data) u1) }
    )
    
    (var-set credential-nonce new-credential-id)
    (ok new-credential-id)
  )
)

;; Create talent profile
(define-public (create-profile
    (title (string-ascii 100))
    (bio (string-ascii 500))
    (hourly-rate uint)
  )
  (let
    (
      (new-profile-id (+ (var-get profile-nonce) u1))
    )
    (asserts! (is-none (map-get? profiles { talent: tx-sender })) err-already-exists)
    (asserts! (> hourly-rate u0) err-invalid-input)
    
    (map-set profiles
      { talent: tx-sender }
      {
        profile-id: new-profile-id,
        title: title,
        bio: bio,
        available: true,
        hourly-rate: hourly-rate,
        total-projects: u0,
        avg-rating: u0,
        created-at: block-height,
        updated-at: block-height
      }
    )
    
    (var-set profile-nonce new-profile-id)
    (ok new-profile-id)
  )
)

;; Update profile
(define-public (update-profile
    (title (string-ascii 100))
    (bio (string-ascii 500))
    (hourly-rate uint)
    (available bool)
  )
  (let
    (
      (profile (unwrap! (map-get? profiles { talent: tx-sender }) err-not-found))
    )
    (asserts! (> hourly-rate u0) err-invalid-input)
    
    (map-set profiles
      { talent: tx-sender }
      (merge profile {
        title: title,
        bio: bio,
        hourly-rate: hourly-rate,
        available: available,
        updated-at: block-height
      })
    )
    
    (ok true)
  )
)

;; Create project
(define-public (create-project
    (title (string-ascii 100))
    (description (string-ascii 500))
    (required-skills (string-ascii 200))
    (budget uint)
    (duration-days uint)
  )
  (let
    (
      (new-project-id (+ (var-get project-nonce) u1))
    )
    (asserts! (> budget u0) err-invalid-input)
    (asserts! (> duration-days u0) err-invalid-input)
    
    (map-set projects
      { project-id: new-project-id }
      {
        client: tx-sender,
        title: title,
        description: description,
        required-skills: required-skills,
        budget: budget,
        duration-days: duration-days,
        status: project-open,
        matched-talent: none,
        created-at: block-height,
        started-at: none,
        completed-at: none
      }
    )
    
    (var-set project-nonce new-project-id)
    (ok new-project-id)
  )
)

;; Match talent to project
(define-public (match-project (project-id uint) (talent principal))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
      (profile (unwrap! (map-get? profiles { talent: talent }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get client project)) err-unauthorized)
    (asserts! (is-eq (get status project) project-open) err-invalid-status)
    (asserts! (get available profile) err-not-available)
    
    ;; Update project
    (map-set projects
      { project-id: project-id }
      (merge project {
        status: project-matched,
        matched-talent: (some talent)
      })
    )
    
    ;; Mark talent as unavailable
    (map-set profiles
      { talent: talent }
      (merge profile { available: false })
    )
    
    (ok true)
  )
)

;; Start project
(define-public (start-project (project-id uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get client project)) err-unauthorized)
    (asserts! (is-eq (get status project) project-matched) err-invalid-status)
    
    (map-set projects
      { project-id: project-id }
      (merge project {
        status: project-in-progress,
        started-at: (some block-height)
      })
    )
    
    (ok true)
  )
)

;; Complete project
(define-public (complete-project (project-id uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
      (talent (unwrap! (get matched-talent project) err-not-found))
      (profile (unwrap! (map-get? profiles { talent: talent }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get client project)) err-unauthorized)
    (asserts! (is-eq (get status project) project-in-progress) err-invalid-status)
    
    ;; Update project
    (map-set projects
      { project-id: project-id }
      (merge project {
        status: project-completed,
        completed-at: (some block-height)
      })
    )
    
    ;; Update talent profile
    (map-set profiles
      { talent: talent }
      (merge profile {
        total-projects: (+ (get total-projects profile) u1),
        available: true
      })
    )
    
    (ok true)
  )
)

;; Record performance
(define-public (record-performance
    (project-id uint)
    (rating uint)
    (feedback (string-ascii 500))
    (on-time bool)
    (on-budget bool)
    (would-rehire bool)
  )
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
      (talent (unwrap! (get matched-talent project) err-not-found))
      (profile (unwrap! (map-get? profiles { talent: talent }) err-not-found))
      (new-record-id (+ (var-get performance-nonce) u1))
    )
    (asserts! (is-eq tx-sender (get client project)) err-unauthorized)
    (asserts! (is-eq (get status project) project-completed) err-invalid-status)
    (asserts! (and (>= rating rating-poor) (<= rating rating-outstanding)) err-invalid-input)
    
    ;; Create performance record
    (map-set performance-records
      { record-id: new-record-id }
      {
        project-id: project-id,
        talent: talent,
        client: tx-sender,
        rating: rating,
        feedback: feedback,
        on-time: on-time,
        on-budget: on-budget,
        would-rehire: would-rehire,
        recorded-at: block-height
      }
    )
    
    ;; Update talent average rating
    (let
      (
        (total-projects (get total-projects profile))
        (current-avg (get avg-rating profile))
        (new-avg (if (is-eq total-projects u1)
                     rating
                     (/ (+ (* current-avg (- total-projects u1)) rating) total-projects)))
      )
      (map-set profiles
        { talent: talent }
        (merge profile { avg-rating: new-avg })
      )
    )
    
    (var-set performance-nonce new-record-id)
    (ok new-record-id)
  )
)

;; Create escrow for project
(define-public (create-project-escrow (project-id uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
      (talent (unwrap! (get matched-talent project) err-not-found))
    )
    (asserts! (is-eq tx-sender (get client project)) err-unauthorized)
    (asserts! (is-eq (get status project) project-matched) err-invalid-status)
    
    (map-set escrows
      { project-id: project-id }
      {
        total-amount: (get budget project),
        released-amount: u0,
        client: tx-sender,
        talent: talent
      }
    )
    
    (ok (get budget project))
  )
)

;; Distribute payment
(define-public (distribute-payment
    (project-id uint)
    (amount uint)
    (milestone (string-ascii 100))
  )
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
      (escrow (unwrap! (map-get? escrows { project-id: project-id }) err-not-found))
      (talent (unwrap! (get matched-talent project) err-not-found))
      (new-payment-id (+ (var-get payment-nonce) u1))
    )
    (asserts! (is-eq tx-sender (get client project)) err-unauthorized)
    (asserts! (<= (+ (get released-amount escrow) amount) (get total-amount escrow)) err-insufficient-funds)
    
    ;; Create payment record
    (map-set payments
      { payment-id: new-payment-id }
      {
        project-id: project-id,
        from: tx-sender,
        to: talent,
        amount: amount,
        milestone: milestone,
        released: true,
        released-at: (some block-height)
      }
    )
    
    ;; Update escrow
    (map-set escrows
      { project-id: project-id }
      (merge escrow { released-amount: (+ (get released-amount escrow) amount) })
    )
    
    (var-set payment-nonce new-payment-id)
    (ok new-payment-id)
  )
)

;; Revoke credential
(define-public (revoke-credential (credential-id uint))
  (let
    (
      (credential (unwrap! (map-get? credentials { credential-id: credential-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get issuer credential)) err-unauthorized)
    
    (map-set credentials
      { credential-id: credential-id }
      (merge credential { valid: false })
    )
    
    (ok true)
  )
)

;; Cancel project (before matching)
(define-public (cancel-project (project-id uint))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get client project)) err-unauthorized)
    (asserts! (is-eq (get status project) project-open) err-invalid-status)
    
    (map-set projects
      { project-id: project-id }
      (merge project { status: project-cancelled })
    )
    
    (ok true)
  )
)


;; title: skill-credential-manager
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

