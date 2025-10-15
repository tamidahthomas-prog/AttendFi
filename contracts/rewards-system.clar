;; AttendFi Rewards System Contract
;; Manages token rewards and incentives for school attendance

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-INSUFFICIENT-BALANCE (err u201))
(define-constant ERR-INVALID-AMOUNT (err u202))
(define-constant ERR-STUDENT-NOT-FOUND (err u203))
(define-constant ERR-SCHOOL-NOT-FOUND (err u204))
(define-constant ERR-REWARD-ALREADY-CLAIMED (err u205))
(define-constant ERR-INVALID-STREAK (err u206))
(define-constant ERR-TRANSFER-FAILED (err u207))
(define-constant ERR-INVALID-RECIPIENT (err u208))
(define-constant ERR-REWARD-CALCULATION_ERROR (err u209))

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Token constants
(define-constant TOKEN-NAME "AttendFi Token")
(define-constant TOKEN-SYMBOL "ATFI")
(define-constant TOKEN-DECIMALS u6)
(define-constant TOKEN-MAX-SUPPLY u1000000000000) ;; 1 million tokens with 6 decimals

;; Reward constants
(define-constant BASE-DAILY-REWARD u100000) ;; 0.1 ATFI per day
(define-constant STREAK-BONUS-RATE u10) ;; 10% bonus per streak milestone
(define-constant PERFECT-ATTENDANCE-BONUS u1000000) ;; 1 ATFI for perfect monthly attendance
(define-constant MAX-STREAK-BONUS u500) ;; Maximum 500% bonus

;; Achievement thresholds
(define-constant STREAK-MILESTONE-WEEK u7)
(define-constant STREAK-MILESTONE-MONTH u30)
(define-constant STREAK-MILESTONE-TERM u90)
(define-constant PERFECT-MONTH-THRESHOLD u20) ;; 20+ attendance days in month

;; Student token balances
(define-map student-balances
  { school: principal, student-id: (string-ascii 50) }
  uint
)

;; Daily reward claims tracking
(define-map daily-rewards
  { school: principal, student-id: (string-ascii 50), date: uint }
  {
    base-reward: uint,
    streak-bonus: uint,
    total-reward: uint,
    claimed: bool,
    claim-timestamp: uint
  }
)

;; Monthly achievement tracking
(define-map monthly-achievements
  { school: principal, student-id: (string-ascii 50), month: uint }
  {
    attendance-days: uint,
    total-rewards: uint,
    perfect-attendance-bonus: uint,
    achievement-level: uint
  }
)

;; Student reward statistics
(define-map student-reward-stats
  { school: principal, student-id: (string-ascii 50) }
  {
    total-earned: uint,
    total-claimed: uint,
    highest-streak-bonus: uint,
    monthly-bonuses: uint,
    last-reward-date: uint,
    achievement-count: uint
  }
)

;; System token tracking
(define-data-var total-supply uint u0)
(define-data-var total-rewards-distributed uint u0)
(define-data-var total-active-students uint u0)
(define-data-var rewards-pool uint u0)

;; Reward configuration per school
(define-map school-reward-config
  principal
  {
    daily-reward-rate: uint,
    streak-bonus-enabled: bool,
    perfect-attendance-bonus: uint,
    max-daily-reward: uint,
    custom-multiplier: uint
  }
)

;; Admin management
(define-map admins principal bool)

;; Initialize contract owner as admin
(map-set admins CONTRACT-OWNER true)

;; Read-only functions

;; Check if caller is authorized
(define-read-only (is-authorized (caller principal))
  (or
    (is-eq caller CONTRACT-OWNER)
    (default-to false (map-get? admins caller))
  )
)

;; Get student token balance
(define-read-only (get-student-balance (school principal) (student-id (string-ascii 50)))
  (default-to u0 (map-get? student-balances { school: school, student-id: student-id }))
)

;; Get daily reward details
(define-read-only (get-daily-reward (school principal) (student-id (string-ascii 50)) (date uint))
  (map-get? daily-rewards { school: school, student-id: student-id, date: date })
)

;; Get monthly achievement details
(define-read-only (get-monthly-achievement (school principal) (student-id (string-ascii 50)) (month uint))
  (map-get? monthly-achievements { school: school, student-id: student-id, month: month })
)

;; Get student reward statistics
(define-read-only (get-student-stats (school principal) (student-id (string-ascii 50)))
  (map-get? student-reward-stats { school: school, student-id: student-id })
)

;; Get system token statistics
(define-read-only (get-token-stats)
  {
    total-supply: (var-get total-supply),
    total-rewards-distributed: (var-get total-rewards-distributed),
    total-active-students: (var-get total-active-students),
    rewards-pool: (var-get rewards-pool),
    max-supply: TOKEN-MAX-SUPPLY
  }
)

;; Get school reward configuration
(define-read-only (get-school-config (school principal))
  (default-to
    {
      daily-reward-rate: BASE-DAILY-REWARD,
      streak-bonus-enabled: true,
      perfect-attendance-bonus: PERFECT-ATTENDANCE-BONUS,
      max-daily-reward: (* BASE-DAILY-REWARD u10),
      custom-multiplier: u100
    }
    (map-get? school-reward-config school)
  )
)

;; Calculate streak bonus percentage
(define-read-only (calculate-streak-bonus (streak uint))
  (let
    (
      (milestones (/ streak STREAK-MILESTONE-WEEK))
      (bonus-rate (* milestones STREAK-BONUS-RATE))
    )
    (if (> bonus-rate MAX-STREAK-BONUS)
      MAX-STREAK-BONUS
      bonus-rate
    )
  )
)

;; Calculate daily reward for student
(define-read-only (calculate-daily-reward (school principal) (student-id (string-ascii 50)) (attendance-streak uint))
  (let
    (
      (config (get-school-config school))
      (base-reward (get daily-reward-rate config))
      (streak-bonus-rate (if (get streak-bonus-enabled config)
                          (calculate-streak-bonus attendance-streak)
                          u0))
      (streak-bonus (/ (* base-reward streak-bonus-rate) u100))
      (total-reward (+ base-reward streak-bonus))
    )
    (ok {
      base-reward: base-reward,
      streak-bonus: streak-bonus,
      total-reward: (if (> total-reward (get max-daily-reward config))
                     (get max-daily-reward config)
                     total-reward)
    })
  )
)

;; Private helper functions

;; Update student reward statistics
(define-private (update-student-stats
  (school principal)
  (student-id (string-ascii 50))
  (reward-amount uint)
  (is-bonus bool)
)
  (match (map-get? student-reward-stats { school: school, student-id: student-id })
    existing-stats
    (map-set student-reward-stats
      { school: school, student-id: student-id }
      (merge existing-stats
        {
          total-earned: (+ (get total-earned existing-stats) reward-amount),
          last-reward-date: stacks-block-height,
          monthly-bonuses: (if is-bonus
                            (+ (get monthly-bonuses existing-stats) u1)
                            (get monthly-bonuses existing-stats)),
          achievement-count: (if is-bonus
                              (+ (get achievement-count existing-stats) u1)
                              (get achievement-count existing-stats))
        }
      )
    )
    ;; Create new stats entry
    (map-set student-reward-stats
      { school: school, student-id: student-id }
      {
        total-earned: reward-amount,
        total-claimed: u0,
        highest-streak-bonus: u0,
        monthly-bonuses: (if is-bonus u1 u0),
        last-reward-date: stacks-block-height,
        achievement-count: (if is-bonus u1 u0)
      }
    )
  )
)

;; Mint tokens to rewards pool
(define-private (mint-to-pool (amount uint))
  (let
    (
      (new-supply (+ (var-get total-supply) amount))
    )
    (if (<= new-supply TOKEN-MAX-SUPPLY)
      (begin
        (var-set total-supply new-supply)
        (var-set rewards-pool (+ (var-get rewards-pool) amount))
        (ok true)
      )
      ERR-INVALID-AMOUNT
    )
  )
)

;; Public functions

;; Initialize rewards pool
(define-public (initialize-rewards-pool (initial-amount uint))
  (begin
    ;; Only contract owner can initialize
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    ;; Mint initial tokens to rewards pool
    (try! (mint-to-pool initial-amount))
    
    (ok true)
  )
)

;; Award daily attendance reward
(define-public (award-daily-reward
  (school principal)
  (student-id (string-ascii 50))
  (date uint)
  (attendance-streak uint)
)
  (begin
    ;; Only admins can award rewards
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    
    ;; Check if reward already claimed for this date
    (asserts! (is-none (map-get? daily-rewards { school: school, student-id: student-id, date: date })) ERR-REWARD-ALREADY-CLAIMED)
    
    ;; Calculate reward - since we know it always returns ok, unwrap directly
    (let
      (
        (reward-calc (unwrap-panic (calculate-daily-reward school student-id attendance-streak)))
        (base-reward (get base-reward reward-calc))
        (streak-bonus (get streak-bonus reward-calc))
        (total-reward (get total-reward reward-calc))
      )
      (begin
        ;; Check if rewards pool has sufficient balance
        (asserts! (>= (var-get rewards-pool) total-reward) ERR-INSUFFICIENT-BALANCE)
        
        ;; Record daily reward
        (map-set daily-rewards
          { school: school, student-id: student-id, date: date }
          {
            base-reward: base-reward,
            streak-bonus: streak-bonus,
            total-reward: total-reward,
            claimed: false,
            claim-timestamp: u0
          }
        )
        
        ;; Update student balance
        (map-set student-balances
          { school: school, student-id: student-id }
          (+ (get-student-balance school student-id) total-reward)
        )
        
        ;; Update rewards pool
        (var-set rewards-pool (- (var-get rewards-pool) total-reward))
        (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) total-reward))
        
        ;; Update student statistics
        (update-student-stats school student-id total-reward false)
        
        (ok total-reward)
      )
    )
  )
)

;; Award perfect attendance bonus
(define-public (award-perfect-attendance-bonus
  (school principal)
  (student-id (string-ascii 50))
  (month uint)
  (attendance-days uint)
)
  (begin
    ;; Only admins can award bonuses
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    
    ;; Validate attendance threshold
    (asserts! (>= attendance-days PERFECT-MONTH-THRESHOLD) ERR-INVALID-AMOUNT)
    
    ;; Check if bonus already awarded for this month
    (asserts! (is-none (map-get? monthly-achievements { school: school, student-id: student-id, month: month })) ERR-REWARD-ALREADY-CLAIMED)
    
    (let
      (
        (config (get-school-config school))
        (bonus-amount (get perfect-attendance-bonus config))
      )
      (begin
        ;; Check if rewards pool has sufficient balance
        (asserts! (>= (var-get rewards-pool) bonus-amount) ERR-INSUFFICIENT-BALANCE)
        
        ;; Record monthly achievement
        (map-set monthly-achievements
          { school: school, student-id: student-id, month: month }
          {
            attendance-days: attendance-days,
            total-rewards: bonus-amount,
            perfect-attendance-bonus: bonus-amount,
            achievement-level: u1
          }
        )
        
        ;; Update student balance
        (map-set student-balances
          { school: school, student-id: student-id }
          (+ (get-student-balance school student-id) bonus-amount)
        )
        
        ;; Update rewards pool
        (var-set rewards-pool (- (var-get rewards-pool) bonus-amount))
        (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) bonus-amount))
        
        ;; Update student statistics
        (update-student-stats school student-id bonus-amount true)
        
        (ok bonus-amount)
      )
    )
  )
)

;; Transfer tokens between students
(define-public (transfer-tokens
  (sender-school principal)
  (sender-id (string-ascii 50))
  (recipient-school principal)
  (recipient-id (string-ascii 50))
  (amount uint)
)
  (begin
    ;; Student can only transfer their own tokens
    (asserts! (is-eq tx-sender sender-school) ERR-NOT-AUTHORIZED) ;; Simplified - in production, would verify student identity
    
    ;; Validate amount
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    
    ;; Check sender balance
    (let
      (
        (sender-balance (get-student-balance sender-school sender-id))
        (recipient-balance (get-student-balance recipient-school recipient-id))
      )
      (begin
        ;; Verify sufficient balance
        (asserts! (>= sender-balance amount) ERR-INSUFFICIENT-BALANCE)
        
        ;; Update balances
        (map-set student-balances
          { school: sender-school, student-id: sender-id }
          (- sender-balance amount)
        )
        
        (map-set student-balances
          { school: recipient-school, student-id: recipient-id }
          (+ recipient-balance amount)
        )
        
        (ok true)
      )
    )
  )
)

;; Configure school reward parameters
(define-public (configure-school-rewards
  (school principal)
  (daily-reward-rate uint)
  (streak-bonus-enabled bool)
  (perfect-attendance-bonus uint)
  (max-daily-reward uint)
  (custom-multiplier uint)
)
  (begin
    ;; Only admins can configure rewards
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    
    ;; Validate parameters
    (asserts! (> daily-reward-rate u0) ERR-INVALID-AMOUNT)
    (asserts! (> max-daily-reward u0) ERR-INVALID-AMOUNT)
    (asserts! (> custom-multiplier u0) ERR-INVALID-AMOUNT)
    
    ;; Set configuration
    (map-set school-reward-config school
      {
        daily-reward-rate: daily-reward-rate,
        streak-bonus-enabled: streak-bonus-enabled,
        perfect-attendance-bonus: perfect-attendance-bonus,
        max-daily-reward: max-daily-reward,
        custom-multiplier: custom-multiplier
      }
    )
    
    (ok true)
  )
)

;; Claim accumulated rewards (mark as claimed)
(define-public (claim-daily-reward
  (school principal)
  (student-id (string-ascii 50))
  (date uint)
)
  (begin
    ;; Only student or admin can claim
    (asserts! (or (is-eq tx-sender school) (is-authorized tx-sender)) ERR-NOT-AUTHORIZED)
    
    ;; Update claim status
    (match (map-get? daily-rewards { school: school, student-id: student-id, date: date })
      reward-data
      (begin
        (asserts! (not (get claimed reward-data)) ERR-REWARD-ALREADY-CLAIMED)
        
        (map-set daily-rewards
          { school: school, student-id: student-id, date: date }
          (merge reward-data
            {
              claimed: true,
              claim-timestamp: stacks-block-height
            }
          )
        )
        
        ;; Update student statistics
        (match (map-get? student-reward-stats { school: school, student-id: student-id })
          stats-data
          (map-set student-reward-stats
            { school: school, student-id: student-id }
            (merge stats-data
              { total-claimed: (+ (get total-claimed stats-data) (get total-reward reward-data)) }
            )
          )
          false
        )
        
        (ok (get total-reward reward-data))
      )
      ERR-STUDENT-NOT-FOUND
    )
  )
)

;; Add rewards to pool (for system maintenance)
(define-public (add-to-rewards-pool (amount uint))
  (begin
    ;; Only admins can add to pool
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    
    ;; Add to pool through minting
    (try! (mint-to-pool amount))
    
    (ok true)
  )
)

;; Add system administrator
(define-public (add-admin (new-admin principal))
  (begin
    ;; Only contract owner can add admins
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    ;; Add admin
    (map-set admins new-admin true)
    
    (ok true)
  )
)

;; Remove system administrator
(define-public (remove-admin (admin principal))
  (begin
    ;; Only contract owner can remove admins
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    ;; Cannot remove contract owner
    (asserts! (not (is-eq admin CONTRACT-OWNER)) ERR-INVALID-RECIPIENT)
    
    ;; Remove admin
    (map-delete admins admin)
    
    (ok true)
  )
)

;; title: rewards-system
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

