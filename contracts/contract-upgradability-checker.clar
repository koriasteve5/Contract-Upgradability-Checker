(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u1000))
(define-constant ERR_INVALID_IMPLEMENTATION (err u1001))
(define-constant ERR_UPGRADE_FROZEN (err u1002))
(define-constant ERR_INVALID_VERSION (err u1003))
(define-constant ERR_SAME_IMPLEMENTATION (err u1004))
(define-constant ERR_INSUFFICIENT_DELAY (err u1005))
(define-constant ERR_UPGRADE_NOT_PROPOSED (err u1006))
(define-constant ERR_TIMELOCK_NOT_EXPIRED (err u1007))
(define-constant ERR_INVALID_SELECTOR (err u1008))
(define-constant ERR_STORAGE_INCOMPATIBLE (err u1009))
(define-constant ERR_ALREADY_VOTED (err u1010))
(define-constant ERR_VOTING_ENDED (err u1011))
(define-constant ERR_INSUFFICIENT_SIGNERS (err u1012))
(define-constant ERR_QUORUM_NOT_REACHED (err u1013))
(define-constant ERR_INVALID_SIGNER (err u1014))
(define-constant ERR_DELEGATION_NOT_FOUND (err u1015))
(define-constant ERR_INVALID_DELEGATION (err u1016))

(define-data-var current-implementation principal CONTRACT_OWNER)
(define-data-var upgrade-admin principal CONTRACT_OWNER)
(define-data-var is-frozen bool false)
(define-data-var upgrade-delay uint u144)
(define-data-var contract-version uint u1)
(define-data-var governance-threshold uint u3)
(define-data-var voting-period uint u1008)
(define-data-var pending-admin (optional principal) none)

(define-map proposed-upgrades
  { proposal-id: uint }
  {
    implementation: principal,
    proposed-at: uint,
    proposed-by: principal,
    version: uint,
    storage-layout-hash: (buff 32),
    function-selectors: (list 20 (string-ascii 50))
  }
)

(define-map implementation-history
  { version: uint }
  {
    implementation: principal,
    activated-at: uint,
    activated-by: principal,
    storage-layout-hash: (buff 32)
  }
)

(define-map storage-layouts
  { implementation: principal }
  {
    layout-hash: (buff 32),
    variable-count: uint,
    map-count: uint,
    is-compatible: bool
  }
)

(define-map function-registry
  { implementation: principal, selector: (string-ascii 50) }
  {
    exists: bool,
    is-public: bool,
    parameter-types: (string-ascii 200)
  }
)

(define-map authorized-signers
  { signer: principal }
  { is-active: bool, added-at: uint }
)

(define-map proposal-votes
  { proposal-id: uint, voter: principal }
  { vote-type: bool, voted-at: uint }
)

(define-map voting-delegations
  { delegator: principal }
  { delegatee: principal, created-at: uint }
)

(define-map proposal-governance
  { proposal-id: uint }
  {
    votes-for: uint,
    votes-against: uint,
    voting-ends-at: uint,
    is-approved: bool,
    total-signers: uint
  }
)

(define-data-var next-proposal-id uint u1)
(define-data-var total-signers uint u1)
(define-data-var next-audit-id uint u1)

(define-map audit-events
  { audit-id: uint }
  {
    event-type: (string-ascii 30),
    actor: principal,
    timestamp: uint,
    proposal-id: uint,
    details: (string-ascii 500),
    block-height: uint
  }
)

(define-read-only (get-current-implementation)
  (ok (var-get current-implementation))
)

(define-read-only (get-upgrade-admin)
  (ok (var-get upgrade-admin))
)

(define-read-only (get-contract-version)
  (ok (var-get contract-version))
)

(define-read-only (is-contract-frozen)
  (ok (var-get is-frozen))
)

(define-read-only (get-upgrade-delay)
  (ok (var-get upgrade-delay))
)

(define-read-only (get-governance-threshold)
  (ok (var-get governance-threshold))
)

(define-read-only (get-voting-period)
  (ok (var-get voting-period))
)

(define-read-only (get-total-signers)
  (ok (var-get total-signers))
)

(define-read-only (get-audit-event (audit-id uint))
  (ok (map-get? audit-events { audit-id: audit-id }))
)

(define-read-only (get-next-audit-id)
  (ok (var-get next-audit-id))
)

(define-read-only (is-authorized-signer (signer principal))
  (match (map-get? authorized-signers { signer: signer })
    signer-info (ok (get is-active signer-info))
    (ok false)
  )
)

(define-read-only (get-proposal-governance (proposal-id uint))
  (ok (map-get? proposal-governance { proposal-id: proposal-id }))
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (ok (map-get? proposal-votes { proposal-id: proposal-id, voter: voter }))
)

(define-read-only (get-proposal (proposal-id uint))
  (ok (map-get? proposed-upgrades { proposal-id: proposal-id }))
)

(define-read-only (get-implementation-info (version uint))
  (ok (map-get? implementation-history { version: version }))
)

(define-read-only (get-storage-layout (implementation principal))
  (ok (map-get? storage-layouts { implementation: implementation }))
)

(define-read-only (check-function-compatibility (old-impl principal) (new-impl principal) (selector (string-ascii 50)))
  (let (
    (old-func (map-get? function-registry { implementation: old-impl, selector: selector }))
    (new-func (map-get? function-registry { implementation: new-impl, selector: selector }))
  )
    (match old-func
      old-fn (match new-func
        new-fn (ok (and 
          (is-eq (get is-public old-fn) (get is-public new-fn))
          (is-eq (get parameter-types old-fn) (get parameter-types new-fn))
        ))
        (ok false)
      )
      (ok true)
    )
  )
)

(define-read-only (validate-storage-compatibility (old-impl principal) (new-impl principal))
  (let (
    (old-layout (map-get? storage-layouts { implementation: old-impl }))
    (new-layout (map-get? storage-layouts { implementation: new-impl }))
  )
    (match old-layout
      old-l (match new-layout
        new-l (ok (and
          (>= (get variable-count new-l) (get variable-count old-l))
          (>= (get map-count new-l) (get map-count old-l))
          (get is-compatible new-l)
        ))
        (ok false)
      )
      (ok true)
    )
  )
)

(define-read-only (calculate-storage-hash (var-count uint) (map-count uint))
  (ok (keccak256 (concat 
    (unwrap-panic (to-consensus-buff? var-count))
    (unwrap-panic (to-consensus-buff? map-count))
  )))
)

(define-public (set-upgrade-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get upgrade-admin)) ERR_UNAUTHORIZED)
    (var-set upgrade-admin new-admin)
    (ok true)
  )
)

(define-public (set-upgrade-delay (new-delay uint))
  (begin
    (asserts! (is-eq tx-sender (var-get upgrade-admin)) ERR_UNAUTHORIZED)
    (asserts! (not (var-get is-frozen)) ERR_UPGRADE_FROZEN)
    (var-set upgrade-delay new-delay)
    (ok true)
  )
)

(define-public (set-governance-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender (var-get upgrade-admin)) ERR_UNAUTHORIZED)
    (asserts! (not (var-get is-frozen)) ERR_UPGRADE_FROZEN)
    (asserts! (> new-threshold u0) ERR_INSUFFICIENT_SIGNERS)
    (asserts! (<= new-threshold (var-get total-signers)) ERR_INSUFFICIENT_SIGNERS)
    (var-set governance-threshold new-threshold)
    (ok true)
  )
)

(define-public (set-voting-period (new-period uint))
  (begin
    (asserts! (is-eq tx-sender (var-get upgrade-admin)) ERR_UNAUTHORIZED)
    (asserts! (not (var-get is-frozen)) ERR_UPGRADE_FROZEN)
    (var-set voting-period new-period)
    (ok true)
  )
)

(define-public (add-signer (new-signer principal))
  (begin
    (asserts! (is-eq tx-sender (var-get upgrade-admin)) ERR_UNAUTHORIZED)
    (asserts! (not (var-get is-frozen)) ERR_UPGRADE_FROZEN)
    (asserts! (is-none (map-get? authorized-signers { signer: new-signer })) ERR_ALREADY_VOTED)
    
    (map-set authorized-signers
      { signer: new-signer }
      { is-active: true, added-at: stacks-block-height }
    )
    
    (var-set total-signers (+ (var-get total-signers) u1))
    (ok true)
  )
)

(define-public (remove-signer (signer principal))
  (let (
    (signer-info (unwrap! (map-get? authorized-signers { signer: signer }) ERR_INVALID_SIGNER))
    (current-total (var-get total-signers))
    (current-threshold (var-get governance-threshold))
  )
    (asserts! (is-eq tx-sender (var-get upgrade-admin)) ERR_UNAUTHORIZED)
    (asserts! (not (var-get is-frozen)) ERR_UPGRADE_FROZEN)
    (asserts! (get is-active signer-info) ERR_INVALID_SIGNER)
    (asserts! (> current-total u1) ERR_INSUFFICIENT_SIGNERS)
    
    (map-set authorized-signers
      { signer: signer }
      { is-active: false, added-at: (get added-at signer-info) }
    )
    
    (var-set total-signers (- current-total u1))
    
    (if (> current-threshold (- current-total u1))
      (var-set governance-threshold (- current-total u1))
      true
    )
    
    (ok true)
  )
)

(define-public (freeze-upgrades)
  (begin
    (asserts! (is-eq tx-sender (var-get upgrade-admin)) ERR_UNAUTHORIZED)
    (var-set is-frozen true)
    (ok true)
  )
)

(define-public (register-implementation 
  (implementation principal)
  (var-count uint)
  (map-count uint)
  (selectors (list 20 (string-ascii 50)))
  (param-types (list 20 (string-ascii 200)))
)
  (let (
    (layout-hash (unwrap! (calculate-storage-hash var-count map-count) ERR_INVALID_IMPLEMENTATION))
  )
    (asserts! (is-eq tx-sender (var-get upgrade-admin)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (len selectors) (len param-types)) ERR_INVALID_SELECTOR)
    
    (map-set storage-layouts
      { implementation: implementation }
      {
        layout-hash: layout-hash,
        variable-count: var-count,
        map-count: map-count,
        is-compatible: true
      }
    )
    
    (ok true)
  )
)

(define-public (register-function 
  (implementation principal)
  (selector (string-ascii 50))
  (param-type (string-ascii 200))
)
  (begin
    (asserts! (is-eq tx-sender (var-get upgrade-admin)) ERR_UNAUTHORIZED)
    (map-set function-registry
      { implementation: implementation, selector: selector }
      {
        exists: true,
        is-public: true,
        parameter-types: param-type
      }
    )
    (ok true)
  )
)

(define-public (vote-on-proposal (proposal-id uint) (vote-for bool))
  (let (
    (proposal (unwrap! (map-get? proposed-upgrades { proposal-id: proposal-id }) ERR_UPGRADE_NOT_PROPOSED))
    (governance-info (unwrap! (map-get? proposal-governance { proposal-id: proposal-id }) ERR_UPGRADE_NOT_PROPOSED))
    (existing-vote (map-get? proposal-votes { proposal-id: proposal-id, voter: tx-sender }))
    (signer-info (unwrap! (map-get? authorized-signers { signer: tx-sender }) ERR_INVALID_SIGNER))
    (vote-direction (if vote-for "FOR" "AGAINST"))
  )
    (asserts! (get is-active signer-info) ERR_INVALID_SIGNER)
    (asserts! (is-none existing-vote) ERR_ALREADY_VOTED)
    (asserts! (<= stacks-block-height (get voting-ends-at governance-info)) ERR_VOTING_ENDED)

    (map-set proposal-votes
      { proposal-id: proposal-id, voter: tx-sender }
      { vote-type: vote-for, voted-at: stacks-block-height }
    )

    (let (
      (new-votes-for (if vote-for (+ (get votes-for governance-info) u1) (get votes-for governance-info)))
      (new-votes-against (if vote-for (get votes-against governance-info) (+ (get votes-against governance-info) u1)))
      (threshold (var-get governance-threshold))
      (is-now-approved (>= new-votes-for threshold))
    )
      (map-set proposal-governance
        { proposal-id: proposal-id }
        {
          votes-for: new-votes-for,
          votes-against: new-votes-against,
          voting-ends-at: (get voting-ends-at governance-info),
          is-approved: is-now-approved,
          total-signers: (get total-signers governance-info)
        }
      )

      (log-audit-event "VOTE_CAST" proposal-id vote-direction)
      (ok { approved: is-now-approved, votes-for: new-votes-for, votes-against: new-votes-against })
    )
  )
)

(define-read-only (get-pending-admin)
  (ok (var-get pending-admin))
)

(define-public (initiate-admin-transfer (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get upgrade-admin)) ERR_UNAUTHORIZED)
    (var-set pending-admin (some new-admin))
    (ok true)
  )
)

(define-public (accept-admin-transfer)
  (let (
    (pending (unwrap! (var-get pending-admin) ERR_UNAUTHORIZED))
  )
    (asserts! (is-eq tx-sender pending) ERR_UNAUTHORIZED)
    (var-set upgrade-admin pending)
    (var-set pending-admin none)
    (ok true)
  )
)

(define-public (propose-upgrade
  (new-implementation principal)
  (storage-layout-hash (buff 32))
  (function-selectors (list 20 (string-ascii 50)))
)
  (let (
    (proposal-id (var-get next-proposal-id))
    (current-impl (var-get current-implementation))
    (voting-ends-at (+ stacks-block-height (var-get voting-period)))
    (current-signers (var-get total-signers))
  )
    (asserts! (unwrap-panic (is-authorized-signer tx-sender)) ERR_INVALID_SIGNER)
    (asserts! (not (var-get is-frozen)) ERR_UPGRADE_FROZEN)
    (asserts! (not (is-eq new-implementation current-impl)) ERR_SAME_IMPLEMENTATION)
    (asserts! (> current-signers u0) ERR_INSUFFICIENT_SIGNERS)

    (map-set proposed-upgrades
      { proposal-id: proposal-id }
      {
        implementation: new-implementation,
        proposed-at: stacks-block-height,
        proposed-by: tx-sender,
        version: (+ (var-get contract-version) u1),
        storage-layout-hash: storage-layout-hash,
        function-selectors: function-selectors
      }
    )

    (map-set proposal-governance
      { proposal-id: proposal-id }
      {
        votes-for: u0,
        votes-against: u0,
        voting-ends-at: voting-ends-at,
        is-approved: false,
        total-signers: current-signers
      }
    )

    (var-set next-proposal-id (+ proposal-id u1))
    (log-audit-event "PROPOSAL_CREATED" proposal-id "Upgrade proposal initiated")
    (ok proposal-id)
  )
)

(define-public (execute-upgrade (proposal-id uint))
  (let (
    (proposal (unwrap! (map-get? proposed-upgrades { proposal-id: proposal-id }) ERR_UPGRADE_NOT_PROPOSED))
    (governance-info (unwrap! (map-get? proposal-governance { proposal-id: proposal-id }) ERR_UPGRADE_NOT_PROPOSED))
    (current-impl (var-get current-implementation))
    (time-elapsed (- stacks-block-height (get proposed-at proposal)))
    (required-delay (var-get upgrade-delay))
    (new-version (+ (var-get contract-version) u1))
    (signer-info (unwrap! (map-get? authorized-signers { signer: tx-sender }) ERR_INVALID_SIGNER))
  )
    (asserts! (get is-active signer-info) ERR_INVALID_SIGNER)
    (asserts! (not (var-get is-frozen)) ERR_UPGRADE_FROZEN)
    (asserts! (get is-approved governance-info) ERR_QUORUM_NOT_REACHED)
    (asserts! (> stacks-block-height (get voting-ends-at governance-info)) ERR_VOTING_ENDED)
    (asserts! (>= time-elapsed required-delay) ERR_TIMELOCK_NOT_EXPIRED)

    (unwrap! (validate-storage-compatibility current-impl (get implementation proposal)) ERR_STORAGE_INCOMPATIBLE)

    (map-set implementation-history
      { version: new-version }
      {
        implementation: (get implementation proposal),
        activated-at: stacks-block-height,
        activated-by: tx-sender,
        storage-layout-hash: (get storage-layout-hash proposal)
      }
    )

    (var-set current-implementation (get implementation proposal))
    (var-set contract-version new-version)

    (map-delete proposed-upgrades { proposal-id: proposal-id })
    (map-delete proposal-governance { proposal-id: proposal-id })
    (log-audit-event "UPGRADE_EXECUTED" proposal-id "Upgrade successfully activated")
    (ok new-version)
  )
)

(define-public (cancel-upgrade (proposal-id uint))
  (let (
    (proposal (unwrap! (map-get? proposed-upgrades { proposal-id: proposal-id }) ERR_UPGRADE_NOT_PROPOSED))
  )
    (asserts! (is-eq tx-sender (var-get upgrade-admin)) ERR_UNAUTHORIZED)
    (map-delete proposed-upgrades { proposal-id: proposal-id })
    (log-audit-event "PROPOSAL_CANCELLED" proposal-id "Upgrade proposal cancelled")
    (ok true)
  )
)

(define-public (validate-upgrade-safety 
  (old-impl principal) 
  (new-impl principal)
  (selectors (list 20 (string-ascii 50)))
)
  (let (
    (storage-check (unwrap! (validate-storage-compatibility old-impl new-impl) ERR_STORAGE_INCOMPATIBLE))
    (function-checks (map check-selector-compatibility selectors))
  )
    (asserts! storage-check ERR_STORAGE_INCOMPATIBLE)
    (asserts! (fold and function-checks true) ERR_INVALID_SELECTOR)
    (ok true)
  )
)

(define-private (check-selector-compatibility (selector (string-ascii 50)))
  (let (
    (current-impl (var-get current-implementation))
  )
    (unwrap-panic (check-function-compatibility current-impl current-impl selector))
  )
)

(define-private (log-audit-event (event-type (string-ascii 30)) (proposal-id uint) (details (string-ascii 500)))
  (let (
    (audit-id (var-get next-audit-id))
  )
    (map-set audit-events
      { audit-id: audit-id }
      {
        event-type: event-type,
        actor: tx-sender,
        timestamp: stacks-block-height,
        proposal-id: proposal-id,
        details: details,
        block-height: stacks-block-height
      }
    )
    (var-set next-audit-id (+ audit-id u1))
    audit-id
  )
)

(define-public (emergency-pause)
  (begin
    (asserts! (is-eq tx-sender (var-get upgrade-admin)) ERR_UNAUTHORIZED)
    (var-set is-frozen true)
    (ok true)
  )
)

(define-read-only (get-upgrade-timeline (proposal-id uint))
  (match (map-get? proposed-upgrades { proposal-id: proposal-id })
    proposal (let (
      (proposed-at (get proposed-at proposal))
      (delay (var-get upgrade-delay))
      (executable-at (+ proposed-at delay))
    )
      (ok {
        proposed-at: proposed-at,
        executable-at: executable-at,
        blocks-remaining: (if (> executable-at stacks-block-height) 
          (- executable-at stacks-block-height) 
          u0)
      })
    )
    ERR_UPGRADE_NOT_PROPOSED
  )
)

(define-read-only (check-implementation-health (implementation principal))
  (match (map-get? storage-layouts { implementation: implementation })
    layout (ok {
      is-registered: true,
      variable-count: (get variable-count layout),
      map-count: (get map-count layout),
      is-compatible: (get is-compatible layout),
      layout-hash: (get layout-hash layout)
    })
    (ok {
      is-registered: false,
      variable-count: u0,
      map-count: u0,
      is-compatible: false,
      layout-hash: 0x00000000000000000000000000000000000000000000000000000000000000
    })
  )
)

(define-read-only (get-all-versions)
  (let (
    (current-ver (var-get contract-version))
  )
    (ok (map get-version-info (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10)))
  )
)

(define-private (get-version-info (version uint))
  (map-get? implementation-history { version: version })
)

(define-public (delegate-call (target principal) (function-name (string-ascii 50)) (args (buff 2048)))
  (let (
    (current-impl (var-get current-implementation))
  )
    (asserts! (is-eq target current-impl) ERR_INVALID_IMPLEMENTATION)
    (ok args)
  )
)

(define-read-only (predict-upgrade-gas (proposal-id uint))
  (match (map-get? proposed-upgrades { proposal-id: proposal-id })
    proposal (let (
      (new-impl (get implementation proposal))
      (selectors (get function-selectors proposal))
      (base-cost u5000)
      (per-function-cost u200)
      (selector-count (len selectors))
    )
      (ok (+ base-cost (* per-function-cost selector-count)))
    )
    ERR_UPGRADE_NOT_PROPOSED
  )
)

(define-public (batch-validate-functions 
  (implementation principal) 
  (selectors (list 20 (string-ascii 50)))
  (param-types (list 20 (string-ascii 200)))
)
  (begin
    (asserts! (is-eq tx-sender (var-get upgrade-admin)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (len selectors) (len param-types)) ERR_INVALID_SELECTOR)
    (ok (fold validate-selector-length selectors true))
  )
)

(define-private (validate-selector-length (selector (string-ascii 50)) (acc bool))
  (and 
    acc
    (> (len selector) u0)
    (< (len selector) u51)
  )
)

(define-read-only (simulate-upgrade-impact (old-impl principal) (new-impl principal))
  (let (
    (old-layout (unwrap-panic (get-storage-layout old-impl)))
    (new-layout (unwrap-panic (get-storage-layout new-impl)))
  )
    (match old-layout
      old-l (match new-layout
        new-l (ok {
          variable-delta: (- (get variable-count new-l) (get variable-count old-l)),
          map-delta: (- (get map-count new-l) (get map-count old-l)),
          compatibility-score: (if (get is-compatible new-l) u100 u0),
          risk-level: (if (and 
            (>= (get variable-count new-l) (get variable-count old-l))
            (>= (get map-count new-l) (get map-count old-l))
          ) u1 u3)
        })
        (err ERR_INVALID_IMPLEMENTATION)
      )
      (err ERR_INVALID_IMPLEMENTATION)
    )
  )
)

(define-public (rollback-to-version (target-version uint))
  (let (
    (current-ver (var-get contract-version))
    (target-info (unwrap! (map-get? implementation-history { version: target-version }) ERR_INVALID_VERSION))
  )
    (asserts! (is-eq tx-sender (var-get upgrade-admin)) ERR_UNAUTHORIZED)
    (asserts! (not (var-get is-frozen)) ERR_UPGRADE_FROZEN)
    (asserts! (< target-version current-ver) ERR_INVALID_VERSION)
    
    (var-set current-implementation (get implementation target-info))
    (var-set contract-version target-version)
    
    (ok target-version)
  )
)

(define-read-only (get-upgrade-path (from-version uint) (to-version uint))
  (let (
    (version-diff (- to-version from-version))
  )
    (ok {
      steps-required: version-diff,
      is-direct: (is-eq version-diff u1),
      estimated-blocks: (* version-diff (var-get upgrade-delay)),
      risk-assessment: (if (> version-diff u3) u3 u1)
    })
  )
)

(define-read-only (get-audit-trail (start-id uint) (end-id uint))
  (ok (map fetch-audit-event (list start-id (+ start-id u1) (+ start-id u2) (+ start-id u3) (+ start-id u4))))
)

(define-private (fetch-audit-event (audit-id uint))
  (map-get? audit-events { audit-id: audit-id })
)

(map-set implementation-history
  { version: u1 }
  {
    implementation: CONTRACT_OWNER,
    activated-at: stacks-block-height,
    activated-by: CONTRACT_OWNER,
    storage-layout-hash: 0x0000000000000000000000000000000000000000000000000000000000000000
  }
)

(map-set storage-layouts
  { implementation: CONTRACT_OWNER }
  {
    layout-hash: 0x0000000000000000000000000000000000000000000000000000000000000000,
    variable-count: u6,
    map-count: u4,
    is-compatible: true
  }
)

(map-set authorized-signers
  { signer: CONTRACT_OWNER }
  { is-active: true, added-at: stacks-block-height }
)

(define-data-var maintenance-start uint u0)
(define-data-var maintenance-end uint u0)

(define-read-only (get-maintenance-window)
  (ok { start: (var-get maintenance-start), end: (var-get maintenance-end) })
)

(define-read-only (is-in-maintenance-window)
  (let (
    (start (var-get maintenance-start))
    (end (var-get maintenance-end))
    (height stacks-block-height)
  )
    (ok (and (> end u0) (>= height start) (<= height end)))
  )
)

(define-public (set-maintenance-window (start uint) (end uint))
  (begin
    (asserts! (is-eq tx-sender (var-get upgrade-admin)) ERR_UNAUTHORIZED)
    (asserts! (< start end) ERR_INVALID_VERSION)
    (var-set maintenance-start start)
    (var-set maintenance-end end)
    (ok true)
  )
)

(define-public (refresh-freeze-status)
  (let (
    (start (var-get maintenance-start))
    (end (var-get maintenance-end))
    (height stacks-block-height)
    (in-window (and (> end u0) (>= height start) (<= height end)))
  )
    (asserts! (is-eq tx-sender (var-get upgrade-admin)) ERR_UNAUTHORIZED)
    (var-set is-frozen in-window)
    (ok in-window)
  )
)

(define-public (set-delegation (delegatee principal))
  (begin
    (asserts! (not (is-eq tx-sender delegatee)) ERR_INVALID_DELEGATION)
    (map-set voting-delegations
      { delegator: tx-sender }
      { delegatee: delegatee, created-at: stacks-block-height }
    )
    (ok true)
  )
)

(define-public (revoke-delegation)
  (begin
    (map-delete voting-delegations { delegator: tx-sender })
    (ok true)
  )
)

(define-public (cast-proxy-vote (proposal-id uint) (vote-for bool) (delegator principal))
  (let (
    (delegation (unwrap! (map-get? voting-delegations { delegator: delegator }) ERR_DELEGATION_NOT_FOUND))
    (proposal (unwrap! (map-get? proposed-upgrades { proposal-id: proposal-id }) ERR_UPGRADE_NOT_PROPOSED))
    (governance-info (unwrap! (map-get? proposal-governance { proposal-id: proposal-id }) ERR_UPGRADE_NOT_PROPOSED))
    (existing-vote (map-get? proposal-votes { proposal-id: proposal-id, voter: delegator }))
    (signer-info (unwrap! (map-get? authorized-signers { signer: delegator }) ERR_INVALID_SIGNER))
    (vote-direction (if vote-for "FOR" "AGAINST"))
  )
    (asserts! (is-eq (get delegatee delegation) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (get is-active signer-info) ERR_INVALID_SIGNER)
    (asserts! (is-none existing-vote) ERR_ALREADY_VOTED)
    (asserts! (<= stacks-block-height (get voting-ends-at governance-info)) ERR_VOTING_ENDED)

    (map-set proposal-votes
      { proposal-id: proposal-id, voter: delegator }
      { vote-type: vote-for, voted-at: stacks-block-height }
    )

    (let (
      (new-votes-for (if vote-for (+ (get votes-for governance-info) u1) (get votes-for governance-info)))
      (new-votes-against (if vote-for (get votes-against governance-info) (+ (get votes-against governance-info) u1)))
      (threshold (var-get governance-threshold))
      (is-now-approved (>= new-votes-for threshold))
    )
      (map-set proposal-governance
        { proposal-id: proposal-id }
        {
          votes-for: new-votes-for,
          votes-against: new-votes-against,
          voting-ends-at: (get voting-ends-at governance-info),
          is-approved: is-now-approved,
          total-signers: (get total-signers governance-info)
        }
      )

      (log-audit-event "PROXY_VOTE_CAST" proposal-id vote-direction)
      (ok { approved: is-now-approved, votes-for: new-votes-for, votes-against: new-votes-against })
    )
  )
)
