(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_INVALID_ESCROW (err u101))
(define-constant ERR_INSUFFICIENT_FUNDS (err u102))
(define-constant ERR_ESCROW_NOT_ACTIVE (err u103))
(define-constant ERR_ESCROW_EXPIRED (err u104))
(define-constant ERR_ALREADY_DISPUTED (err u105))
(define-constant ERR_NOT_IN_DISPUTE (err u106))
(define-constant ERR_INVALID_VOTE (err u107))
(define-constant ERR_VOTING_ENDED (err u108))

(define-data-var escrow-counter uint u0)
(define-data-var arbitrator-fee-percentage uint u5)

(define-map escrows
  uint
  {
    client: principal,
    freelancer: principal,
    amount: uint,
    description: (string-ascii 256),
    status: (string-ascii 20),
    created-at: uint,
    deadline: uint,
    dispute-id: (optional uint)
  }
)

(define-map disputes
  uint
  {
    escrow-id: uint,
    reason: (string-ascii 256),
    created-at: uint,
    voting-end: uint,
    client-votes: uint,
    freelancer-votes: uint,
    resolved: bool,
    winner: (optional principal)
  }
)

(define-map arbitrators principal bool)

(define-map arbitrator-votes
  { dispute-id: uint, arbitrator: principal }
  { vote: (string-ascii 20), voted-at: uint }
)

(define-public (add-arbitrator (arbitrator principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (ok (map-set arbitrators arbitrator true))
  )
)

(define-public (remove-arbitrator (arbitrator principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (ok (map-delete arbitrators arbitrator))
  )
)

(define-public (create-escrow (freelancer principal) (amount uint) (description (string-ascii 256)) (deadline-blocks uint))
  (let
    (
      (escrow-id (+ (var-get escrow-counter) u1))
      (current-block stacks-block-height)
    )
    (asserts! (> amount u0) ERR_INSUFFICIENT_FUNDS)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (map-set escrows escrow-id
      {
        client: tx-sender,
        freelancer: freelancer,
        amount: amount,
        description: description,
        status: "active",
        created-at: current-block,
        deadline: (+ current-block deadline-blocks),
        dispute-id: none
      }
    )
    (var-set escrow-counter escrow-id)
    (ok escrow-id)
  )
)

(define-public (release-payment (escrow-id uint))
  (let
    (
      (escrow (unwrap! (map-get? escrows escrow-id) ERR_INVALID_ESCROW))
    )
    (asserts! (is-eq tx-sender (get client escrow)) ERR_NOT_AUTHORIZED)
    (asserts! (is-eq (get status escrow) "active") ERR_ESCROW_NOT_ACTIVE)
    (try! (as-contract (stx-transfer? (get amount escrow) tx-sender (get freelancer escrow))))
    (map-set escrows escrow-id (merge escrow { status: "completed" }))
    (ok true)
  )
)

(define-public (refund-client (escrow-id uint))
  (let
    (
      (escrow (unwrap! (map-get? escrows escrow-id) ERR_INVALID_ESCROW))
    )
    (asserts! (is-eq tx-sender (get client escrow)) ERR_NOT_AUTHORIZED)
    (asserts! (is-eq (get status escrow) "active") ERR_ESCROW_NOT_ACTIVE)
    (asserts! (> stacks-block-height (get deadline escrow)) ERR_ESCROW_EXPIRED)
    (try! (as-contract (stx-transfer? (get amount escrow) tx-sender (get client escrow))))
    (map-set escrows escrow-id (merge escrow { status: "refunded" }))
    (ok true)
  )
)

(define-public (create-dispute (escrow-id uint) (reason (string-ascii 256)))
  (let
    (
      (escrow (unwrap! (map-get? escrows escrow-id) ERR_INVALID_ESCROW))
      (dispute-id (+ escrow-id u1000))
    )
    (asserts! (or (is-eq tx-sender (get client escrow)) (is-eq tx-sender (get freelancer escrow))) ERR_NOT_AUTHORIZED)
    (asserts! (is-eq (get status escrow) "active") ERR_ESCROW_NOT_ACTIVE)
    (asserts! (is-none (get dispute-id escrow)) ERR_ALREADY_DISPUTED)
    (map-set disputes dispute-id
      {
        escrow-id: escrow-id,
        reason: reason,
        created-at: stacks-block-height,
        voting-end: (+ stacks-block-height u144),
        client-votes: u0,
        freelancer-votes: u0,
        resolved: false,
        winner: none
      }
    )
    (map-set escrows escrow-id (merge escrow { status: "disputed", dispute-id: (some dispute-id) }))
    (ok dispute-id)
  )
)

(define-public (vote-dispute (dispute-id uint) (vote-for (string-ascii 20)))
  (let
    (
      (dispute (unwrap! (map-get? disputes dispute-id) ERR_INVALID_ESCROW))
      (arbitrator-valid (default-to false (map-get? arbitrators tx-sender)))
    )
    (asserts! arbitrator-valid ERR_NOT_AUTHORIZED)
    (asserts! (not (get resolved dispute)) ERR_NOT_IN_DISPUTE)
    (asserts! (<= stacks-block-height (get voting-end dispute)) ERR_VOTING_ENDED)
    (asserts! (or (is-eq vote-for "client") (is-eq vote-for "freelancer")) ERR_INVALID_VOTE)
    (map-set arbitrator-votes { dispute-id: dispute-id, arbitrator: tx-sender }
      { vote: vote-for, voted-at: stacks-block-height }
    )
    (if (is-eq vote-for "client")
      (map-set disputes dispute-id (merge dispute { client-votes: (+ (get client-votes dispute) u1) }))
      (map-set disputes dispute-id (merge dispute { freelancer-votes: (+ (get freelancer-votes dispute) u1) }))
    )
    (ok true)
  )
)

(define-public (resolve-dispute (dispute-id uint))
  (let
    (
      (dispute (unwrap! (map-get? disputes dispute-id) ERR_INVALID_ESCROW))
      (escrow (unwrap! (map-get? escrows (get escrow-id dispute)) ERR_INVALID_ESCROW))
      (client-votes (get client-votes dispute))
      (freelancer-votes (get freelancer-votes dispute))
      (arbitrator-fee (/ (* (get amount escrow) (var-get arbitrator-fee-percentage)) u100))
      (payout-amount (- (get amount escrow) arbitrator-fee))
    )
    (asserts! (> stacks-block-height (get voting-end dispute)) ERR_VOTING_ENDED)
    (asserts! (not (get resolved dispute)) ERR_NOT_IN_DISPUTE)
    (if (> client-votes freelancer-votes)
      (begin
        (try! (as-contract (stx-transfer? payout-amount tx-sender (get client escrow))))
        (try! (as-contract (stx-transfer? arbitrator-fee tx-sender CONTRACT_OWNER)))
        (map-set disputes dispute-id (merge dispute { resolved: true, winner: (some (get client escrow)) }))
        (map-set escrows (get escrow-id dispute) (merge escrow { status: "resolved-client" }))
      )
      (begin
        (try! (as-contract (stx-transfer? payout-amount tx-sender (get freelancer escrow))))
        (try! (as-contract (stx-transfer? arbitrator-fee tx-sender CONTRACT_OWNER)))
        (map-set disputes dispute-id (merge dispute { resolved: true, winner: (some (get freelancer escrow)) }))
        (map-set escrows (get escrow-id dispute) (merge escrow { status: "resolved-freelancer" }))
      )
    )
    (ok true)
  )
)

(define-public (update-arbitrator-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (<= new-fee u20) ERR_INVALID_ESCROW)
    (ok (var-set arbitrator-fee-percentage new-fee))
  )
)

(define-read-only (get-escrow (escrow-id uint))
  (map-get? escrows escrow-id)
)

(define-read-only (get-dispute (dispute-id uint))
  (map-get? disputes dispute-id)
)

(define-read-only (get-arbitrator-vote (dispute-id uint) (arbitrator principal))
  (map-get? arbitrator-votes { dispute-id: dispute-id, arbitrator: arbitrator })
)

(define-read-only (is-arbitrator (address principal))
  (default-to false (map-get? arbitrators address))
)

(define-read-only (get-escrow-counter)
  (var-get escrow-counter)
)

(define-read-only (get-arbitrator-fee)
  (var-get arbitrator-fee-percentage)
)

(define-read-only (get-contract-balance)
  (stx-get-balance (as-contract tx-sender))
)
