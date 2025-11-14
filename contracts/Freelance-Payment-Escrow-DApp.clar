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

(define-constant ERR_ALREADY_RATED (err u109))
(define-constant ERR_INVALID_RATING (err u110))
(define-constant ERR_CANNOT_RATE_SELF (err u111))

(define-constant ERR_INVALID_TEMPLATE (err u112))
(define-constant ERR_TEMPLATE_INACTIVE (err u113))
(define-constant ERR_TEMPLATE_EXPIRED (err u114))

(define-constant ERR_EMERGENCY_TOO_EARLY (err u115))
(define-constant ERR_EMERGENCY_ALREADY_USED (err u116))

(define-constant ERR_INVALID_AMENDMENT (err u117))
(define-constant ERR_AMENDMENT_EXPIRED (err u118))
(define-constant ERR_ALREADY_RESPONDED (err u119))

(define-data-var amendment-counter uint u0)

(define-data-var template-counter uint u0)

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

(define-data-var milestone-counter uint u0)

(define-map milestones
  uint
  {
    escrow-id: uint,
    title: (string-ascii 64),
    amount: uint,
    status: (string-ascii 20),
    created-at: uint,
    completed-at: (optional uint)
  }
)

(define-map escrow-milestones
  uint
  (list 10 uint)
)

(define-public (create-milestone (escrow-id uint) (title (string-ascii 64)) (amount uint))
  (let
    (
      (escrow (unwrap! (map-get? escrows escrow-id) ERR_INVALID_ESCROW))
      (milestone-id (+ (var-get milestone-counter) u1))
      (existing-milestones (default-to (list) (map-get? escrow-milestones escrow-id)))
    )
    (asserts! (is-eq tx-sender (get client escrow)) ERR_NOT_AUTHORIZED)
    (asserts! (is-eq (get status escrow) "active") ERR_ESCROW_NOT_ACTIVE)
    (asserts! (> amount u0) ERR_INSUFFICIENT_FUNDS)
    (asserts! (<= (len existing-milestones) u9) ERR_INVALID_ESCROW)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (map-set milestones milestone-id
      {
        escrow-id: escrow-id,
        title: title,
        amount: amount,
        status: "pending",
        created-at: stacks-block-height,
        completed-at: none
      }
    )
    (map-set escrow-milestones escrow-id (unwrap! (as-max-len? (append existing-milestones milestone-id) u10) ERR_INVALID_ESCROW))
    (var-set milestone-counter milestone-id)
    (ok milestone-id)
  )
)

(define-public (complete-milestone (milestone-id uint))
  (let
    (
      (milestone (unwrap! (map-get? milestones milestone-id) ERR_INVALID_ESCROW))
      (escrow (unwrap! (map-get? escrows (get escrow-id milestone)) ERR_INVALID_ESCROW))
    )
    (asserts! (is-eq tx-sender (get client escrow)) ERR_NOT_AUTHORIZED)
    (asserts! (is-eq (get status milestone) "pending") ERR_ESCROW_NOT_ACTIVE)
    (try! (as-contract (stx-transfer? (get amount milestone) tx-sender (get freelancer escrow))))
    (map-set milestones milestone-id (merge milestone { status: "completed", completed-at: (some stacks-block-height) }))
    (ok true)
  )
)

(define-read-only (get-milestone (milestone-id uint))
  (map-get? milestones milestone-id)
)

(define-read-only (get-escrow-milestones (escrow-id uint))
  (map-get? escrow-milestones escrow-id)
)

(define-read-only (get-milestone-counter)
  (var-get milestone-counter)
)


(define-map freelancer-stats
  principal
  {
    total-escrows: uint,
    completed-escrows: uint,
    total-earnings: uint,
    average-rating: uint,
    total-ratings: uint,
    dispute-losses: uint
  }
)

(define-map escrow-ratings
  { escrow-id: uint, rater: principal }
  { rating: uint, comment: (string-ascii 128), rated-at: uint }
)

(define-private (update-freelancer-completion (freelancer principal) (amount uint))
  (let
    (
      (current-stats (default-to 
        { total-escrows: u0, completed-escrows: u0, total-earnings: u0, 
          average-rating: u0, total-ratings: u0, dispute-losses: u0 }
        (map-get? freelancer-stats freelancer)))
    )
    (map-set freelancer-stats freelancer
      (merge current-stats {
        completed-escrows: (+ (get completed-escrows current-stats) u1),
        total-earnings: (+ (get total-earnings current-stats) amount)
      })
    )
  )
)

(define-private (update-freelancer-dispute-loss (freelancer principal))
  (let
    (
      (current-stats (default-to 
        { total-escrows: u0, completed-escrows: u0, total-earnings: u0, 
          average-rating: u0, total-ratings: u0, dispute-losses: u0 }
        (map-get? freelancer-stats freelancer)))
    )
    (map-set freelancer-stats freelancer
      (merge current-stats {
        dispute-losses: (+ (get dispute-losses current-stats) u1)
      })
    )
  )
)

(define-public (rate-freelancer (escrow-id uint) (rating uint) (comment (string-ascii 128)))
  (let
    (
      (escrow (unwrap! (map-get? escrows escrow-id) ERR_INVALID_ESCROW))
      (freelancer (get freelancer escrow))
      (current-stats (default-to 
        { total-escrows: u0, completed-escrows: u0, total-earnings: u0, 
          average-rating: u0, total-ratings: u0, dispute-losses: u0 }
        (map-get? freelancer-stats freelancer)))
      (new-total-ratings (+ (get total-ratings current-stats) u1))
      (new-average (/ (+ (* (get average-rating current-stats) (get total-ratings current-stats)) rating) new-total-ratings))
    )
    (asserts! (is-eq tx-sender (get client escrow)) ERR_NOT_AUTHORIZED)
    (asserts! (is-eq (get status escrow) "completed") ERR_ESCROW_NOT_ACTIVE)
    (asserts! (and (>= rating u1) (<= rating u5)) ERR_INVALID_RATING)
    (asserts! (not (is-eq tx-sender freelancer)) ERR_CANNOT_RATE_SELF)
    (asserts! (is-none (map-get? escrow-ratings { escrow-id: escrow-id, rater: tx-sender })) ERR_ALREADY_RATED)
    (map-set escrow-ratings { escrow-id: escrow-id, rater: tx-sender }
      { rating: rating, comment: comment, rated-at: stacks-block-height }
    )
    (map-set freelancer-stats freelancer
      (merge current-stats {
        average-rating: new-average,
        total-ratings: new-total-ratings
      })
    )
    (ok true)
  )
)

(define-read-only (get-freelancer-reputation (freelancer principal))
  (map-get? freelancer-stats freelancer)
)

(define-read-only (get-escrow-rating (escrow-id uint) (rater principal))
  (map-get? escrow-ratings { escrow-id: escrow-id, rater: rater })
)

(define-read-only (calculate-reputation-score (freelancer principal))
  (let
    (
      (stats (unwrap! (map-get? freelancer-stats freelancer) (err u0)))
      (completion-rate (if (> (get total-escrows stats) u0)
        (/ (* (get completed-escrows stats) u100) (get total-escrows stats))
        u0))
      (dispute-penalty (if (> (get completed-escrows stats) u0)
        (/ (* (get dispute-losses stats) u20) (get completed-escrows stats))
        u0))
      (rating-score (if (> (get total-ratings stats) u0)
        (* (get average-rating stats) u20)
        u0))
      (base-score (+ completion-rate rating-score))
      (final-score (if (>= base-score dispute-penalty) (- base-score dispute-penalty) u0))
    )
    (ok final-score)
  )
)


(define-map escrow-templates
  uint
  {
    creator: principal,
    title: (string-ascii 64),
    description: (string-ascii 256),
    amount: uint,
    deadline-blocks: uint,
    max-uses: uint,
    current-uses: uint,
    active: bool,
    created-at: uint,
    expires-at: (optional uint)
  }
)

(define-map template-usage
  { template-id: uint, freelancer: principal }
  { escrow-id: uint, used-at: uint }
)

(define-public (create-template (title (string-ascii 64)) (description (string-ascii 256)) 
                               (amount uint) (deadline-blocks uint) (max-uses uint) 
                               (expires-in-blocks (optional uint)))
  (let
    (
      (template-id (+ (var-get template-counter) u1))
      (expires-at (match expires-in-blocks
        some-blocks (some (+ stacks-block-height some-blocks))
        none))
    )
    (asserts! (> amount u0) ERR_INSUFFICIENT_FUNDS)
    (asserts! (> deadline-blocks u0) ERR_INVALID_TEMPLATE)
    (asserts! (> max-uses u0) ERR_INVALID_TEMPLATE)
    (map-set escrow-templates template-id
      {
        creator: tx-sender,
        title: title,
        description: description,
        amount: amount,
        deadline-blocks: deadline-blocks,
        max-uses: max-uses,
        current-uses: u0,
        active: true,
        created-at: stacks-block-height,
        expires-at: expires-at
      }
    )
    (var-set template-counter template-id)
    (ok template-id)
  )
)

(define-public (accept-template (template-id uint))
  (let
    (
      (template (unwrap! (map-get? escrow-templates template-id) ERR_INVALID_TEMPLATE))
      (escrow-id (+ (var-get escrow-counter) u1))
    )
    (asserts! (get active template) ERR_TEMPLATE_INACTIVE)
    (asserts! (< (get current-uses template) (get max-uses template)) ERR_INVALID_TEMPLATE)
    (asserts! (match (get expires-at template)
      some-expiry (<= stacks-block-height some-expiry)
      true) ERR_TEMPLATE_EXPIRED)
    (asserts! (is-none (map-get? template-usage { template-id: template-id, freelancer: tx-sender })) ERR_INVALID_TEMPLATE)
    (try! (stx-transfer? (get amount template) (get creator template) (as-contract tx-sender)))
    (map-set escrows escrow-id
      {
        client: (get creator template),
        freelancer: tx-sender,
        amount: (get amount template),
        description: (get description template),
        status: "active",
        created-at: stacks-block-height,
        deadline: (+ stacks-block-height (get deadline-blocks template)),
        dispute-id: none
      }
    )
    (map-set template-usage { template-id: template-id, freelancer: tx-sender }
      { escrow-id: escrow-id, used-at: stacks-block-height })
    (map-set escrow-templates template-id 
      (merge template { current-uses: (+ (get current-uses template) u1) }))
    (var-set escrow-counter escrow-id)
    (ok escrow-id)
  )
)

(define-public (toggle-template-status (template-id uint))
  (let
    (
      (template (unwrap! (map-get? escrow-templates template-id) ERR_INVALID_TEMPLATE))
    )
    (asserts! (is-eq tx-sender (get creator template)) ERR_NOT_AUTHORIZED)
    (ok (map-set escrow-templates template-id 
         (merge template { active: (not (get active template)) })))
  )
)

(define-read-only (get-template (template-id uint))
  (map-get? escrow-templates template-id)
)

(define-read-only (get-template-usage (template-id uint) (freelancer principal))
  (map-get? template-usage { template-id: template-id, freelancer: freelancer })
)

(define-read-only (get-template-counter)
  (var-get template-counter)
)


(define-map emergency-withdrawals
  uint
  { triggered-at: uint, freelancer-amount: uint, client-amount: uint }
)

(define-public (emergency-withdraw (escrow-id uint))
  (let
    (
      (escrow (unwrap! (map-get? escrows escrow-id) ERR_INVALID_ESCROW))
      (created-at (get created-at escrow))
      (deadline (get deadline escrow))
      (current-block stacks-block-height)
      (total-duration (- deadline created-at))
      (elapsed-time (- current-block created-at))
      (elapsed-percentage (/ (* elapsed-time u100) total-duration))
      (escrow-amount (get amount escrow))
      (freelancer-payout (if (>= elapsed-percentage u80)
                           (/ (* escrow-amount u70) u100)
                           (if (>= elapsed-percentage u65)
                             (/ (* escrow-amount u50) u100)
                             (/ (* escrow-amount u30) u100))))
      (client-refund (- escrow-amount freelancer-payout))
    )
    (asserts! (is-eq tx-sender (get freelancer escrow)) ERR_NOT_AUTHORIZED)
    (asserts! (is-eq (get status escrow) "active") ERR_ESCROW_NOT_ACTIVE)
    (asserts! (>= elapsed-percentage u50) ERR_EMERGENCY_TOO_EARLY)
    (asserts! (< current-block deadline) ERR_ESCROW_EXPIRED)
    (asserts! (is-none (map-get? emergency-withdrawals escrow-id)) ERR_EMERGENCY_ALREADY_USED)
    
    (try! (as-contract (stx-transfer? freelancer-payout tx-sender (get freelancer escrow))))
    (try! (as-contract (stx-transfer? client-refund tx-sender (get client escrow))))
    
    (map-set emergency-withdrawals escrow-id
      {
        triggered-at: current-block,
        freelancer-amount: freelancer-payout,
        client-amount: client-refund
      })
    
    (map-set escrows escrow-id (merge escrow { status: "emergency-withdrawn" }))
    (ok { freelancer-amount: freelancer-payout, client-amount: client-refund })
  )
)

(define-read-only (get-emergency-status (escrow-id uint))
  (let
    (
      (escrow (unwrap! (map-get? escrows escrow-id) ERR_INVALID_ESCROW))
      (created-at (get created-at escrow))
      (deadline (get deadline escrow))
      (current-block stacks-block-height)
      (total-duration (- deadline created-at))
      (elapsed-time (- current-block created-at))
      (elapsed-percentage (/ (* elapsed-time u100) total-duration))
      (escrow-amount (get amount escrow))
      (eligible (and 
                  (>= elapsed-percentage u50)
                  (< current-block deadline)
                  (is-eq (get status escrow) "active")))
      (freelancer-payout (if (>= elapsed-percentage u80)
                           (/ (* escrow-amount u70) u100)
                           (if (>= elapsed-percentage u65)
                             (/ (* escrow-amount u50) u100)
                             (/ (* escrow-amount u30) u100))))
    )
    (ok {
      eligible: eligible,
      elapsed-percentage: elapsed-percentage,
      freelancer-payout: freelancer-payout,
      client-refund: (- escrow-amount freelancer-payout)
    })
  )
)

(define-read-only (get-emergency-withdrawal (escrow-id uint))
  (map-get? emergency-withdrawals escrow-id)
)


(define-map amendments
  uint
  {
    escrow-id: uint,
    proposer: principal,
    amount-change: int,
    deadline-change: int,
    new-description: (optional (string-ascii 256)),
    status: (string-ascii 20),
    created-at: uint,
    expires-at: uint
  }
)

(define-map amendment-responses
  { amendment-id: uint, party: principal }
  { accepted: bool, responded-at: uint }
)

(define-public (propose-amendment (escrow-id uint) (amount-change int) (deadline-change int) (new-description (optional (string-ascii 256))) (valid-for-blocks uint))
  (let
    (
      (escrow (unwrap! (map-get? escrows escrow-id) ERR_INVALID_ESCROW))
      (amendment-id (+ (var-get amendment-counter) u1))
    )
    (asserts! (or (is-eq tx-sender (get client escrow)) (is-eq tx-sender (get freelancer escrow))) ERR_NOT_AUTHORIZED)
    (asserts! (is-eq (get status escrow) "active") ERR_ESCROW_NOT_ACTIVE)
    (asserts! (> valid-for-blocks u0) ERR_INVALID_AMENDMENT)
    (map-set amendments amendment-id
      {
        escrow-id: escrow-id,
        proposer: tx-sender,
        amount-change: amount-change,
        deadline-change: deadline-change,
        new-description: new-description,
        status: "pending",
        created-at: stacks-block-height,
        expires-at: (+ stacks-block-height valid-for-blocks)
      }
    )
    (var-set amendment-counter amendment-id)
    (ok amendment-id)
  )
)

(define-public (respond-to-amendment (amendment-id uint) (accept bool))
  (let
    (
      (amendment (unwrap! (map-get? amendments amendment-id) ERR_INVALID_AMENDMENT))
      (escrow (unwrap! (map-get? escrows (get escrow-id amendment)) ERR_INVALID_ESCROW))
    )
    (asserts! (not (is-eq tx-sender (get proposer amendment))) ERR_NOT_AUTHORIZED)
    (asserts! (or (is-eq tx-sender (get client escrow)) (is-eq tx-sender (get freelancer escrow))) ERR_NOT_AUTHORIZED)
    (asserts! (is-eq (get status amendment) "pending") ERR_INVALID_AMENDMENT)
    (asserts! (<= stacks-block-height (get expires-at amendment)) ERR_AMENDMENT_EXPIRED)
    (asserts! (is-none (map-get? amendment-responses { amendment-id: amendment-id, party: tx-sender })) ERR_ALREADY_RESPONDED)
    (map-set amendment-responses { amendment-id: amendment-id, party: tx-sender }
      { accepted: accept, responded-at: stacks-block-height }
    )
    (begin
      (if accept
        (try! (execute-amendment amendment-id))
        (map-set amendments amendment-id (merge amendment { status: "rejected" }))
      )
      (ok true)
    )
  )
)

(define-private (execute-amendment (amendment-id uint))
  (let
    (
      (amendment (unwrap! (map-get? amendments amendment-id) ERR_INVALID_AMENDMENT))
      (escrow (unwrap! (map-get? escrows (get escrow-id amendment)) ERR_INVALID_ESCROW))
      (new-amount (to-uint (+ (to-int (get amount escrow)) (get amount-change amendment))))
      (new-deadline (to-uint (+ (to-int (get deadline escrow)) (get deadline-change amendment))))
    )
    (if (> (get amount-change amendment) 0)
      (try! (stx-transfer? (to-uint (get amount-change amendment)) (get client escrow) (as-contract tx-sender)))
      (if (< (get amount-change amendment) 0)
        (try! (as-contract (stx-transfer? (to-uint (- 0 (get amount-change amendment))) tx-sender (get client escrow))))
        true
      )
    )
    (map-set escrows (get escrow-id amendment)
      (merge escrow {
        amount: new-amount,
        deadline: new-deadline,
        description: (default-to (get description escrow) (get new-description amendment))
      })
    )
    (ok (map-set amendments amendment-id (merge amendment { status: "executed" })))
  )
)

(define-read-only (get-amendment (amendment-id uint))
  (map-get? amendments amendment-id)
)

(define-read-only (get-amendment-response (amendment-id uint) (party principal))
  (map-get? amendment-responses { amendment-id: amendment-id, party: party })
)