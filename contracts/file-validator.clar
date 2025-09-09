;; File Validator Smart Contract
;; Manages file integrity, validation, and storage provider reputation in a decentralized network

(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u401))
(define-constant ERR-FILE-NOT-FOUND (err u404))
(define-constant ERR-INVALID-PARAMETERS (err u400))
(define-constant ERR-ALREADY-EXISTS (err u409))
(define-constant ERR-INSUFFICIENT-STAKE (err u402))
(define-constant ERR-VALIDATION-FAILED (err u410))
(define-constant ERR-PROVIDER-NOT-FOUND (err u405))

;; File validation constants
(define-constant MIN-PROVIDER-STAKE u5000000) ;; 5 STX minimum stake
(define-constant VALIDATION-REWARD u100000) ;; 0.1 STX per validation
(define-constant MIN-REDUNDANCY u3) ;; Minimum 3 copies per file
(define-constant MAX-FILE-SIZE u104857600) ;; 100MB max file size
(define-constant VALIDATION-TIMEOUT u1440) ;; 1 day timeout

;; File status enumeration
(define-constant STATUS-PENDING u1)
(define-constant STATUS-VALIDATED u2)
(define-constant STATUS-CORRUPTED u3)
(define-constant STATUS-UNAVAILABLE u4)

;; Data Variables
(define-data-var next-file-id uint u1)
(define-data-var total-files uint u0)
(define-data-var total-providers uint u0)
(define-data-var total-validations uint u0)

;; File registry and metadata
(define-map files uint {
    file-hash: (buff 32),
    file-size: uint,
    uploader: principal,
    upload-block: uint,
    status: uint,
    redundancy-count: uint,
    last-validation-block: uint,
    validation-count: uint,
    availability-score: uint,
    metadata-uri: (optional (string-ascii 512)),
    encryption-key-hash: (optional (buff 32))
})

;; Storage provider registry
(define-map storage-providers principal {
    stake-amount: uint,
    reputation-score: uint,
    files-stored: uint,
    total-validations: uint,
    successful-validations: uint,
    registration-block: uint,
    is-active: bool,
    last-activity-block: uint,
    total-rewards-earned: uint
})

;; File storage locations
(define-map file-locations { file-id: uint, provider: principal } {
    storage-hash: (buff 32),
    storage-block: uint,
    last-proof-block: uint,
    validation-count: uint,
    is-available: bool
})

;; Validation challenges
(define-map validation-challenges uint {
    file-id: uint,
    challenger: principal,
    challenge-block: uint,
    challenge-type: uint,
    expected-hash: (buff 32),
    is-resolved: bool,
    resolution-block: (optional uint)
})

;; Provider performance tracking
(define-map provider-performance principal {
    uptime-percentage: uint,
    response-time-avg: uint,
    bandwidth-capacity: uint,
    storage-capacity: uint,
    last-performance-update: uint
})

;; File access controls
(define-map file-permissions { file-id: uint, user: principal } {
    can-read: bool,
    can-write: bool,
    can-delete: bool,
    granted-by: principal,
    granted-block: uint
})

;; Indices for efficient querying
(define-map provider-files principal (list 100 uint))
(define-map user-files principal (list 200 uint))
(define-map hash-to-file-id (buff 32) uint)

;; Private Functions
(define-private (is-contract-owner)
    (is-eq tx-sender CONTRACT-OWNER))

(define-private (is-registered-provider (provider principal))
    (is-some (map-get? storage-providers provider)))

(define-private (calculate-reputation-score (successful uint) (total uint))
    (if (is-eq total u0) u100 (/ (* successful u100) total)))

(define-private (update-provider-files (provider principal) (file-id uint))
    (let ((current-files (default-to (list) (map-get? provider-files provider))))
        (begin
            (map-set provider-files provider 
                (unwrap! (as-max-len? (append current-files file-id) u100) (err u500)))
            (ok true))))

(define-private (update-user-files (user principal) (file-id uint))
    (let ((current-files (default-to (list) (map-get? user-files user))))
        (begin
            (map-set user-files user 
                (unwrap! (as-max-len? (append current-files file-id) u200) (err u500)))
            (ok true))))

;; Read-only Functions
(define-read-only (get-file-info (file-id uint))
    (map-get? files file-id))

(define-read-only (get-provider-info (provider principal))
    (map-get? storage-providers provider))

(define-read-only (get-file-location (file-id uint) (provider principal))
    (map-get? file-locations { file-id: file-id, provider: provider }))

(define-read-only (get-validation-challenge (challenge-id uint))
    (map-get? validation-challenges challenge-id))

(define-read-only (get-provider-performance (provider principal))
    (map-get? provider-performance provider))

(define-read-only (get-file-permissions (file-id uint) (user principal))
    (map-get? file-permissions { file-id: file-id, user: user }))

(define-read-only (get-provider-files (provider principal))
    (default-to (list) (map-get? provider-files provider)))

(define-read-only (get-user-files (user principal))
    (default-to (list) (map-get? user-files user)))

(define-read-only (get-file-by-hash (file-hash (buff 32)))
    (map-get? hash-to-file-id file-hash))

(define-read-only (get-network-stats)
    {
        total-files: (var-get total-files),
        total-providers: (var-get total-providers),
        total-validations: (var-get total-validations),
        next-file-id: (var-get next-file-id)
    })

;; Public Functions
(define-public (register-storage-provider (stake-amount uint) (storage-capacity uint) (bandwidth-capacity uint))
    (begin
        (asserts! (not (is-registered-provider tx-sender)) ERR-ALREADY-EXISTS)
        (asserts! (>= stake-amount MIN-PROVIDER-STAKE) ERR-INSUFFICIENT-STAKE)
        (asserts! (> storage-capacity u0) ERR-INVALID-PARAMETERS)
        (asserts! (> bandwidth-capacity u0) ERR-INVALID-PARAMETERS)
        ;; Transfer stake
        (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
        ;; Register provider
        (map-set storage-providers tx-sender {
            stake-amount: stake-amount,
            reputation-score: u100,
            files-stored: u0,
            total-validations: u0,
            successful-validations: u0,
            registration-block: block-height,
            is-active: true,
            last-activity-block: block-height,
            total-rewards-earned: u0
        })
        ;; Set initial performance metrics
        (map-set provider-performance tx-sender {
            uptime-percentage: u100,
            response-time-avg: u0,
            bandwidth-capacity: bandwidth-capacity,
            storage-capacity: storage-capacity,
            last-performance-update: block-height
        })
        (var-set total-providers (+ (var-get total-providers) u1))
        (ok true)))

(define-public (upload-file
    (file-hash (buff 32))
    (file-size uint)
    (metadata-uri (optional (string-ascii 512)))
    (encryption-key-hash (optional (buff 32)))
    )
    (let (
        (file-id (var-get next-file-id))
    )
    (begin
        ;; Validate parameters
        (asserts! (> (len file-hash) u0) ERR-INVALID-PARAMETERS)
        (asserts! (> file-size u0) ERR-INVALID-PARAMETERS)
        (asserts! (<= file-size MAX-FILE-SIZE) ERR-INVALID-PARAMETERS)
        ;; Check for duplicate file
        (asserts! (is-none (map-get? hash-to-file-id file-hash)) ERR-ALREADY-EXISTS)
        ;; Create file record
        (map-set files file-id {
            file-hash: file-hash,
            file-size: file-size,
            uploader: tx-sender,
            upload-block: block-height,
            status: STATUS-PENDING,
            redundancy-count: u0,
            last-validation-block: u0,
            validation-count: u0,
            availability-score: u100,
            metadata-uri: metadata-uri,
            encryption-key-hash: encryption-key-hash
        })
        ;; Set hash index
        (map-set hash-to-file-id file-hash file-id)
        ;; Grant full permissions to uploader
        (map-set file-permissions { file-id: file-id, user: tx-sender } {
            can-read: true,
            can-write: true,
            can-delete: true,
            granted-by: tx-sender,
            granted-block: block-height
        })
        ;; Update indices
        (try! (update-user-files tx-sender file-id))
        ;; Update counters
        (var-set next-file-id (+ file-id u1))
        (var-set total-files (+ (var-get total-files) u1))
        (ok file-id))))

(define-public (store-file-copy (file-id uint) (storage-hash (buff 32)))
    (match (map-get? files file-id)
        file-data
        (begin
            (asserts! (is-registered-provider tx-sender) ERR-NOT-AUTHORIZED)
            ;; Record storage location
            (map-set file-locations { file-id: file-id, provider: tx-sender } {
                storage-hash: storage-hash,
                storage-block: block-height,
                last-proof-block: block-height,
                validation-count: u0,
                is-available: true
            })
            ;; Update file redundancy count
            (map-set files file-id (merge file-data {
                redundancy-count: (+ (get redundancy-count file-data) u1)
            }))
            ;; Update provider stats
            (try! (match (map-get? storage-providers tx-sender)
                provider-data
                (begin
                    (map-set storage-providers tx-sender (merge provider-data {
                        files-stored: (+ (get files-stored provider-data) u1),
                        last-activity-block: block-height
                    }))
                    (ok true))
                ERR-PROVIDER-NOT-FOUND))
            ;; Update indices
            (try! (update-provider-files tx-sender file-id))
            (ok true))
        ERR-FILE-NOT-FOUND))

(define-public (validate-file (file-id uint) (provider principal) (validation-hash (buff 32)))
    (match (map-get? files file-id)
        file-data
        (match (map-get? file-locations { file-id: file-id, provider: provider })
            location-data
            (let (
                (is-valid (is-eq validation-hash (get file-hash file-data)))
            )
            (begin
                (asserts! (is-registered-provider tx-sender) ERR-NOT-AUTHORIZED)
                ;; Update location data
                (map-set file-locations { file-id: file-id, provider: provider } (merge location-data {
                    last-proof-block: block-height,
                    validation-count: (+ (get validation-count location-data) u1)
                }))
                ;; Update file validation stats
                (map-set files file-id (merge file-data {
                    last-validation-block: block-height,
                    validation-count: (+ (get validation-count file-data) u1),
                    status: (if is-valid STATUS-VALIDATED STATUS-CORRUPTED)
                }))
                ;; Update provider stats
                (try! (match (map-get? storage-providers provider)
                    provider-data
                    (begin
                        (map-set storage-providers provider (merge provider-data {
                            total-validations: (+ (get total-validations provider-data) u1),
                            successful-validations: (if is-valid 
                                (+ (get successful-validations provider-data) u1)
                                (get successful-validations provider-data)),
                            reputation-score: (calculate-reputation-score 
                                (if is-valid 
                                    (+ (get successful-validations provider-data) u1)
                                    (get successful-validations provider-data))
                                (+ (get total-validations provider-data) u1))
                        }))
                        (ok true))
                    ERR-PROVIDER-NOT-FOUND))
                ;; Reward validator if validation successful
                (if is-valid
                    (try! (as-contract (stx-transfer? VALIDATION-REWARD tx-sender tx-sender)))
                    true)
                (var-set total-validations (+ (var-get total-validations) u1))
                (ok is-valid)))
            ERR-FILE-NOT-FOUND)
        ERR-FILE-NOT-FOUND))

(define-public (grant-file-permission (file-id uint) (user principal) (can-read bool) (can-write bool) (can-delete bool))
    (match (map-get? file-permissions { file-id: file-id, user: tx-sender })
        current-perms
        (begin
            (asserts! (get can-write current-perms) ERR-NOT-AUTHORIZED)
            (map-set file-permissions { file-id: file-id, user: user } {
                can-read: can-read,
                can-write: can-write,
                can-delete: can-delete,
                granted-by: tx-sender,
                granted-block: block-height
            })
            (ok true))
        ERR-NOT-AUTHORIZED))

(define-public (update-provider-performance 
    (provider principal)
    (uptime-percentage uint)
    (response-time-avg uint)
    )
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (asserts! (<= uptime-percentage u100) ERR-INVALID-PARAMETERS)
        (try! (match (map-get? provider-performance provider)
            current-perf
            (begin
                (map-set provider-performance provider (merge current-perf {
                    uptime-percentage: uptime-percentage,
                    response-time-avg: response-time-avg,
                    last-performance-update: block-height
                }))
                (ok true))
            ERR-PROVIDER-NOT-FOUND))
        (ok true)))

(define-public (deactivate-provider (provider principal))
    (begin
        (asserts! (or (is-contract-owner) (is-eq tx-sender provider)) ERR-NOT-AUTHORIZED)
        (match (map-get? storage-providers provider)
            provider-data
            (begin
                (map-set storage-providers provider (merge provider-data {
                    is-active: false
                }))
                ;; Return stake
                (try! (as-contract (stx-transfer? (get stake-amount provider-data) tx-sender provider)))
                (ok true))
            ERR-PROVIDER-NOT-FOUND)))

;; Administrative Functions
(define-public (emergency-file-removal (file-id uint))
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (match (map-get? files file-id)
            file-data
            (begin
                (map-set files file-id (merge file-data {
                    status: STATUS-UNAVAILABLE
                }))
                (ok true))
            ERR-FILE-NOT-FOUND)))


;; title: file-validator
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

