;; Storage Token Smart Contract
;; Token-based incentive system for decentralized storage providers

(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u401))
(define-constant ERR-INSUFFICIENT-BALANCE (err u402))
(define-constant ERR-INVALID-PARAMETERS (err u400))
(define-constant ERR-ALREADY-STAKED (err u409))
(define-constant ERR-NO-STAKE-FOUND (err u404))
(define-constant ERR-REWARD-CLAIMED (err u410))
(define-constant ERR-INSUFFICIENT-REWARDS (err u411))

;; Token constants
(define-constant TOKEN-NAME "StorageToken")
(define-constant TOKEN-SYMBOL "STOR")
(define-constant TOKEN-DECIMALS u6)
(define-constant TOTAL-SUPPLY u1000000000000000) ;; 1 billion tokens with 6 decimals

;; Reward constants
(define-constant STORAGE-REWARD-PER-BLOCK u100) ;; Base reward per block
(define-constant VALIDATION-BONUS u1000) ;; Bonus for successful validation
(define-constant MIN-STAKE-PERIOD u10080) ;; 1 week minimum staking
(define-constant REWARD-POOL-PERCENTAGE u10) ;; 10% of tokens for rewards

;; Data Variables
(define-data-var token-supply uint TOTAL-SUPPLY)
(define-data-var reward-pool uint (/ (* TOTAL-SUPPLY REWARD-POOL-PERCENTAGE) u100))
(define-data-var total-staked uint u0)
(define-data-var next-reward-id uint u1)
(define-data-var reward-epoch-block uint u0)

;; Token balances and allowances
(define-map token-balances principal uint)
(define-map token-allowances { owner: principal, spender: principal } uint)

;; Staking system
(define-map stakes principal {
    amount: uint,
    stake-block: uint,
    last-reward-block: uint,
    total-rewards-earned: uint,
    is-active: bool
})

;; Provider rewards tracking
(define-map provider-rewards principal {
    storage-rewards: uint,
    validation-rewards: uint,
    uptime-rewards: uint,
    total-earned: uint,
    last-claim-block: uint,
    pending-rewards: uint
})

;; Reward distribution records
(define-map reward-distributions uint {
    recipient: principal,
    amount: uint,
    reward-type: uint,
    distribution-block: uint,
    claimed: bool
})

;; Performance multipliers
(define-map performance-multipliers principal {
    uptime-multiplier: uint,
    validation-multiplier: uint,
    storage-multiplier: uint,
    reputation-multiplier: uint
})

;; Token transfer events tracking
(define-map transfer-history uint {
    from: principal,
    to: principal,
    amount: uint,
    block: uint,
    memo: (optional (string-ascii 256))
})

;; Private Functions
(define-private (is-contract-owner)
    (is-eq tx-sender CONTRACT-OWNER))

(define-private (get-balance (account principal))
    (default-to u0 (map-get? token-balances account)))

(define-private (set-balance (account principal) (amount uint))
    (map-set token-balances account amount))

(define-private (calculate-staking-rewards (stake-amount uint) (blocks-staked uint))
    (let (
        (base-reward (/ (* stake-amount STORAGE-REWARD-PER-BLOCK blocks-staked) u1000000))
        (multiplier (default-to u100 (get reputation-multiplier (map-get? performance-multipliers tx-sender))))
    )
    (/ (* base-reward multiplier) u100)))

(define-private (update-reward-pool (amount uint))
    (var-set reward-pool (- (var-get reward-pool) amount)))

;; Read-only Functions
(define-read-only (get-name)
    (ok TOKEN-NAME))

(define-read-only (get-symbol)
    (ok TOKEN-SYMBOL))

(define-read-only (get-decimals)
    (ok TOKEN-DECIMALS))

(define-read-only (get-total-supply)
    (ok (var-get token-supply)))

(define-read-only (get-balance-of (account principal))
    (ok (get-balance account)))

(define-read-only (get-allowance (owner principal) (spender principal))
    (ok (default-to u0 (map-get? token-allowances { owner: owner, spender: spender }))))

(define-read-only (get-stake-info (staker principal))
    (map-get? stakes staker))

(define-read-only (get-provider-rewards (provider principal))
    (map-get? provider-rewards provider))

(define-read-only (get-reward-distribution (reward-id uint))
    (map-get? reward-distributions reward-id))

(define-read-only (get-performance-multipliers (provider principal))
    (map-get? performance-multipliers provider))

(define-read-only (get-contract-stats)
    {
        total-supply: (var-get token-supply),
        reward-pool: (var-get reward-pool),
        total-staked: (var-get total-staked),
        next-reward-id: (var-get next-reward-id)
    })

(define-read-only (calculate-pending-rewards (provider principal))
    (match (map-get? stakes provider)
        stake-info
        (let (
            (blocks-since-last-reward (- block-height (get last-reward-block stake-info)))
            (pending (calculate-staking-rewards (get amount stake-info) blocks-since-last-reward))
        )
        (ok pending))
        (ok u0)))

;; Public Functions - Token Operations
(define-public (transfer (amount uint) (recipient principal) (memo (optional (string-ascii 256))))
    (let (
        (sender-balance (get-balance tx-sender))
    )
    (begin
        (asserts! (>= sender-balance amount) ERR-INSUFFICIENT-BALANCE)
        (asserts! (> amount u0) ERR-INVALID-PARAMETERS)
        ;; Update balances
        (set-balance tx-sender (- sender-balance amount))
        (set-balance recipient (+ (get-balance recipient) amount))
        ;; Record transfer
        (map-set transfer-history (var-get next-reward-id) {
            from: tx-sender,
            to: recipient,
            amount: amount,
            block: block-height,
            memo: memo
        })
        (var-set next-reward-id (+ (var-get next-reward-id) u1))
        (ok true))))

(define-public (approve (spender principal) (amount uint))
    (begin
        (map-set token-allowances { owner: tx-sender, spender: spender } amount)
        (ok true)))

(define-public (transfer-from (owner principal) (recipient principal) (amount uint))
    (let (
        (allowance (unwrap! (get-allowance owner tx-sender) ERR-NOT-AUTHORIZED))
        (owner-balance (get-balance owner))
    )
    (begin
        (asserts! (>= allowance amount) ERR-NOT-AUTHORIZED)
        (asserts! (>= owner-balance amount) ERR-INSUFFICIENT-BALANCE)
        (asserts! (> amount u0) ERR-INVALID-PARAMETERS)
        ;; Update balances and allowance
        (set-balance owner (- owner-balance amount))
        (set-balance recipient (+ (get-balance recipient) amount))
        (map-set token-allowances { owner: owner, spender: tx-sender } (- allowance amount))
        (ok true))))

;; Staking Functions
(define-public (stake-tokens (amount uint))
    (let (
        (user-balance (get-balance tx-sender))
    )
    (begin
        (asserts! (>= user-balance amount) ERR-INSUFFICIENT-BALANCE)
        (asserts! (> amount u0) ERR-INVALID-PARAMETERS)
        (asserts! (is-none (map-get? stakes tx-sender)) ERR-ALREADY-STAKED)
        ;; Transfer tokens to contract for staking
        (set-balance tx-sender (- user-balance amount))
        ;; Create stake record
        (map-set stakes tx-sender {
            amount: amount,
            stake-block: block-height,
            last-reward-block: block-height,
            total-rewards-earned: u0,
            is-active: true
        })
        ;; Initialize provider rewards
        (map-set provider-rewards tx-sender {
            storage-rewards: u0,
            validation-rewards: u0,
            uptime-rewards: u0,
            total-earned: u0,
            last-claim-block: block-height,
            pending-rewards: u0
        })
        ;; Update total staked
        (var-set total-staked (+ (var-get total-staked) amount))
        (ok true))))

(define-public (unstake-tokens)
    (match (map-get? stakes tx-sender)
        stake-info
        (let (
            (staked-amount (get amount stake-info))
            (blocks-staked (- block-height (get stake-block stake-info)))
        )
        (begin
            (asserts! (get is-active stake-info) ERR-NO-STAKE-FOUND)
            (asserts! (>= blocks-staked MIN-STAKE-PERIOD) ERR-INVALID-PARAMETERS)
            ;; Calculate and distribute final rewards
            (let ((final-rewards (calculate-staking-rewards staked-amount blocks-staked)))
                (if (> final-rewards u0)
                    (begin
                        (set-balance tx-sender (+ (get-balance tx-sender) final-rewards))
                        (update-reward-pool final-rewards))
                    true))
            ;; Return staked tokens
            (set-balance tx-sender (+ (get-balance tx-sender) staked-amount))
            ;; Deactivate stake
            (map-set stakes tx-sender (merge stake-info { is-active: false }))
            ;; Update total staked
            (var-set total-staked (- (var-get total-staked) staked-amount))
            (ok staked-amount)))
        ERR-NO-STAKE-FOUND))

;; Reward Distribution Functions
(define-public (distribute-storage-reward (provider principal) (amount uint))
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (asserts! (> amount u0) ERR-INVALID-PARAMETERS)
        (asserts! (>= (var-get reward-pool) amount) ERR-INSUFFICIENT-REWARDS)
        ;; Create reward distribution
        (let ((reward-id (var-get next-reward-id)))
            (map-set reward-distributions reward-id {
                recipient: provider,
                amount: amount,
                reward-type: u1, ;; Storage reward
                distribution-block: block-height,
                claimed: false
            })
            ;; Update provider rewards
            (match (map-get? provider-rewards provider)
                current-rewards
                (map-set provider-rewards provider (merge current-rewards {
                    storage-rewards: (+ (get storage-rewards current-rewards) amount),
                    pending-rewards: (+ (get pending-rewards current-rewards) amount),
                    total-earned: (+ (get total-earned current-rewards) amount)
                }))
                ;; Create new reward record if none exists
                (map-set provider-rewards provider {
                    storage-rewards: amount,
                    validation-rewards: u0,
                    uptime-rewards: u0,
                    total-earned: amount,
                    last-claim-block: u0,
                    pending-rewards: amount
                }))
            (var-set next-reward-id (+ reward-id u1))
            (ok reward-id))))

(define-public (distribute-validation-bonus (provider principal))
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (asserts! (>= (var-get reward-pool) VALIDATION-BONUS) ERR-INSUFFICIENT-REWARDS)
        ;; Distribute validation bonus
        (try! (match (map-get? provider-rewards provider)
            current-rewards
            (begin
                (map-set provider-rewards provider (merge current-rewards {
                    validation-rewards: (+ (get validation-rewards current-rewards) VALIDATION-BONUS),
                    pending-rewards: (+ (get pending-rewards current-rewards) VALIDATION-BONUS),
                    total-earned: (+ (get total-earned current-rewards) VALIDATION-BONUS)
                }))
                (ok true))
            ERR-NOT-AUTHORIZED))
        (update-reward-pool VALIDATION-BONUS)
        (ok VALIDATION-BONUS)))

(define-public (claim-rewards)
    (match (map-get? provider-rewards tx-sender)
        reward-info
        (let (
            (pending (get pending-rewards reward-info))
        )
        (begin
            (asserts! (> pending u0) ERR-INSUFFICIENT-REWARDS)
            ;; Transfer rewards to provider
            (set-balance tx-sender (+ (get-balance tx-sender) pending))
            ;; Update reward record
            (map-set provider-rewards tx-sender (merge reward-info {
                pending-rewards: u0,
                last-claim-block: block-height
            }))
            (ok pending)))
        ERR-NO-STAKE-FOUND))

(define-public (set-performance-multiplier 
    (provider principal)
    (uptime-mult uint)
    (validation-mult uint)
    (storage-mult uint)
    (reputation-mult uint)
    )
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (asserts! (<= uptime-mult u200) ERR-INVALID-PARAMETERS) ;; Max 2x multiplier
        (asserts! (<= validation-mult u200) ERR-INVALID-PARAMETERS)
        (asserts! (<= storage-mult u200) ERR-INVALID-PARAMETERS)
        (asserts! (<= reputation-mult u200) ERR-INVALID-PARAMETERS)
        (map-set performance-multipliers provider {
            uptime-multiplier: uptime-mult,
            validation-multiplier: validation-mult,
            storage-multiplier: storage-mult,
            reputation-multiplier: reputation-mult
        })
        (ok true)))

;; Administrative Functions
(define-public (mint-tokens (recipient principal) (amount uint))
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (asserts! (> amount u0) ERR-INVALID-PARAMETERS)
        (set-balance recipient (+ (get-balance recipient) amount))
        (var-set token-supply (+ (var-get token-supply) amount))
        (ok true)))

(define-public (burn-tokens (amount uint))
    (let (
        (user-balance (get-balance tx-sender))
    )
    (begin
        (asserts! (>= user-balance amount) ERR-INSUFFICIENT-BALANCE)
        (asserts! (> amount u0) ERR-INVALID-PARAMETERS)
        (set-balance tx-sender (- user-balance amount))
        (var-set token-supply (- (var-get token-supply) amount))
        (ok true))))

(define-public (add-to-reward-pool (amount uint))
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (asserts! (> amount u0) ERR-INVALID-PARAMETERS)
        (var-set reward-pool (+ (var-get reward-pool) amount))
        (ok true)))

;; Initialize contract owner balance
(map-set token-balances CONTRACT-OWNER TOTAL-SUPPLY)


;; title: storage-token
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

