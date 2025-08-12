;; Secure Electronic Voting Contract
;; Enables tamper-proof voting for elections and referendums

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-ELECTION-NOT-FOUND (err u201))
(define-constant ERR-ELECTION-NOT-ACTIVE (err u202))
(define-constant ERR-ALREADY-VOTED (err u203))
(define-constant ERR-INVALID-CANDIDATE (err u204))
(define-constant ERR-VOTER-NOT-ELIGIBLE (err u205))
(define-constant ERR-INVALID-ELECTION-TYPE (err u206))

;; Data Variables
(define-data-var next-election-id uint u1)
(define-data-var total-elections uint u0)

;; Data Maps
(define-map elections
  { election-id: uint }
  {
    title: (string-ascii 100),
    description: (string-ascii 500),
    election-type: (string-ascii 20),
    start-block: uint,
    end-block: uint,
    status: (string-ascii 10),
    total-votes: uint,
    jurisdiction: (string-ascii 20)
  }
)

(define-map candidates
  { election-id: uint, candidate-id: uint }
  {
    name: (string-ascii 100),
    description: (string-ascii 300),
    vote-count: uint,
    active: bool
  }
)

(define-map votes
  { election-id: uint, voter-id: (string-ascii 64) }
  {
    candidate-id: uint,
    vote-block: uint,
    vote-hash: (string-ascii 64)
  }
)

(define-map election-candidates
  { election-id: uint }
  { candidate-count: uint }
)

;; Public Functions

;; Create a new election
(define-public (create-election
  (title (string-ascii 100))
  (description (string-ascii 500))
  (election-type (string-ascii 20))
  (duration-blocks uint)
  (jurisdiction (string-ascii 20))
)
  (let (
    (election-id (var-get next-election-id))
    (start-block (+ block-height u1))
    (end-block (+ start-block duration-blocks))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> duration-blocks u0) ERR-INVALID-ELECTION-TYPE)

    ;; Create the election
    (map-set elections
      { election-id: election-id }
      {
        title: title,
        description: description,
        election-type: election-type,
        start-block: start-block,
        end-block: end-block,
        status: "pending",
        total-votes: u0,
        jurisdiction: jurisdiction
      }
    )

    ;; Initialize candidate count
    (map-set election-candidates
      { election-id: election-id }
      { candidate-count: u0 }
    )

    ;; Update counters
    (var-set next-election-id (+ election-id u1))
    (var-set total-elections (+ (var-get total-elections) u1))

    (ok election-id)
  )
)

;; Add candidate to election
(define-public (add-candidate
  (election-id uint)
  (name (string-ascii 100))
  (description (string-ascii 300))
)
  (let (
    (election-info (unwrap! (map-get? elections { election-id: election-id }) ERR-ELECTION-NOT-FOUND))
    (candidate-info (unwrap! (map-get? election-candidates { election-id: election-id }) ERR-ELECTION-NOT-FOUND))
    (candidate-id (+ (get candidate-count candidate-info) u1))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status election-info) "pending") ERR-ELECTION-NOT-ACTIVE)

    ;; Add the candidate
    (map-set candidates
      { election-id: election-id, candidate-id: candidate-id }
      {
        name: name,
        description: description,
        vote-count: u0,
        active: true
      }
    )

    ;; Update candidate count
    (map-set election-candidates
      { election-id: election-id }
      { candidate-count: candidate-id }
    )

    (ok candidate-id)
  )
)

;; Start an election
(define-public (start-election (election-id uint))
  (let (
    (election-info (unwrap! (map-get? elections { election-id: election-id }) ERR-ELECTION-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status election-info) "pending") ERR-ELECTION-NOT-ACTIVE)
    (asserts! (>= block-height (get start-block election-info)) ERR-ELECTION-NOT-ACTIVE)

    ;; Start the election
    (map-set elections
      { election-id: election-id }
      (merge election-info { status: "active" })
    )

    (ok true)
  )
)

;; Cast a vote
(define-public (cast-vote
  (election-id uint)
  (candidate-id uint)
  (voter-id (string-ascii 64))
  (vote-hash (string-ascii 64))
)
  (let (
    (election-info (unwrap! (map-get? elections { election-id: election-id }) ERR-ELECTION-NOT-FOUND))
    (candidate-info (unwrap! (map-get? candidates { election-id: election-id, candidate-id: candidate-id }) ERR-INVALID-CANDIDATE))
    (existing-vote (map-get? votes { election-id: election-id, voter-id: voter-id }))
  )
    ;; Verify election is active and within voting period
    (asserts! (is-eq (get status election-info) "active") ERR-ELECTION-NOT-ACTIVE)
    (asserts! (>= block-height (get start-block election-info)) ERR-ELECTION-NOT-ACTIVE)
    (asserts! (<= block-height (get end-block election-info)) ERR-ELECTION-NOT-ACTIVE)

    ;; Verify voter hasn't already voted
    (asserts! (is-none existing-vote) ERR-ALREADY-VOTED)

    ;; Verify candidate is active
    (asserts! (get active candidate-info) ERR-INVALID-CANDIDATE)

    ;; Record the vote
    (map-set votes
      { election-id: election-id, voter-id: voter-id }
      {
        candidate-id: candidate-id,
        vote-block: block-height,
        vote-hash: vote-hash
      }
    )

    ;; Update candidate vote count
    (map-set candidates
      { election-id: election-id, candidate-id: candidate-id }
      (merge candidate-info { vote-count: (+ (get vote-count candidate-info) u1) })
    )

    ;; Update total votes
    (map-set elections
      { election-id: election-id }
      (merge election-info { total-votes: (+ (get total-votes election-info) u1) })
    )

    (ok true)
  )
)

;; End an election
(define-public (end-election (election-id uint))
  (let (
    (election-info (unwrap! (map-get? elections { election-id: election-id }) ERR-ELECTION-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status election-info) "active") ERR-ELECTION-NOT-ACTIVE)
    (asserts! (>= block-height (get end-block election-info)) ERR-ELECTION-NOT-ACTIVE)

    ;; End the election
    (map-set elections
      { election-id: election-id }
      (merge election-info { status: "ended" })
    )

    (ok true)
  )
)

;; Read-only Functions

;; Get election information
(define-read-only (get-election-info (election-id uint))
  (map-get? elections { election-id: election-id })
)

;; Get candidate information
(define-read-only (get-candidate-info (election-id uint) (candidate-id uint))
  (map-get? candidates { election-id: election-id, candidate-id: candidate-id })
)

;; Get vote information
(define-read-only (get-vote-info (election-id uint) (voter-id (string-ascii 64)))
  (map-get? votes { election-id: election-id, voter-id: voter-id })
)

;; Check if voter has voted
(define-read-only (has-voted (election-id uint) (voter-id (string-ascii 64)))
  (is-some (map-get? votes { election-id: election-id, voter-id: voter-id }))
)

;; Get election results
(define-read-only (get-election-results (election-id uint))
  (let (
    (election-info (map-get? elections { election-id: election-id }))
    (candidate-count-info (map-get? election-candidates { election-id: election-id }))
  )
    (match election-info
      election (match candidate-count-info
        count-info (ok {
          election: election,
          candidate-count: (get candidate-count count-info)
        })
        (err ERR-ELECTION-NOT-FOUND)
      )
      (err ERR-ELECTION-NOT-FOUND)
    )
  )
)

;; Get total elections
(define-read-only (get-total-elections)
  (var-get total-elections)
)
