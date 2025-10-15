;; AttendFi Attendance Registry Contract
;; Manages schools, students, and attendance tracking for token rewards

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-SCHOOL-EXISTS (err u101))
(define-constant ERR-SCHOOL-NOT-FOUND (err u102))
(define-constant ERR-STUDENT-EXISTS (err u103))
(define-constant ERR-STUDENT-NOT-FOUND (err u104))
(define-constant ERR-INVALID-INPUT (err u105))
(define-constant ERR-ATTENDANCE-EXISTS (err u106))
(define-constant ERR-INVALID-DATE (err u107))
(define-constant ERR-SCHOOL-INACTIVE (err u108))
(define-constant ERR-STUDENT-INACTIVE (err u109))

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Grade level constants
(define-constant GRADE-ELEMENTARY u1)
(define-constant GRADE-MIDDLE u2)
(define-constant GRADE-HIGH u3)

;; Attendance status constants
(define-constant ATTENDANCE-PRESENT u1)
(define-constant ATTENDANCE-ABSENT u2)
(define-constant ATTENDANCE-LATE u3)
(define-constant ATTENDANCE-EXCUSED u4)

;; School registry
(define-map schools
  principal
  {
    name: (string-ascii 100),
    address: (string-ascii 200),
    district: (string-ascii 100),
    principal-name: (string-ascii 100),
    registration-date: uint,
    is-active: bool,
    total-students: uint,
    grade-levels: uint
  }
)

;; Student registry
(define-map students
  { school: principal, student-id: (string-ascii 50) }
  {
    name: (string-ascii 100),
    grade-level: uint,
    enrollment-date: uint,
    is-active: bool,
    total-attendance-days: uint,
    total-school-days: uint,
    current-streak: uint,
    longest-streak: uint,
    last-attendance-date: uint
  }
)

;; Daily attendance records
(define-map attendance-records
  { school: principal, student-id: (string-ascii 50), date: uint }
  {
    status: uint,
    timestamp: uint,
    notes: (string-ascii 200),
    recorded-by: principal
  }
)

;; School statistics
(define-map school-stats
  { school: principal, date: uint }
  {
    total-enrolled: uint,
    students-present: uint,
    students-absent: uint,
    students-late: uint,
    attendance-rate: uint
  }
)

;; System tracking
(define-data-var total-schools uint u0)
(define-data-var total-students uint u0)
(define-data-var total-attendance-records uint u0)

;; Admin management
(define-map admins principal bool)
(define-map school-admins { school: principal, admin: principal } bool)

;; Initialize contract owner as admin
(map-set admins CONTRACT-OWNER true)

;; Read-only functions

;; Check if caller is system admin
(define-read-only (is-admin (caller principal))
  (or
    (is-eq caller CONTRACT-OWNER)
    (default-to false (map-get? admins caller))
  )
)

;; Check if caller is school admin
(define-read-only (is-school-admin (caller principal) (school principal))
  (or
    (is-admin caller)
    (default-to false (map-get? school-admins { school: school, admin: caller }))
  )
)

;; Get school information
(define-read-only (get-school (school principal))
  (map-get? schools school)
)

;; Get student information
(define-read-only (get-student (school principal) (student-id (string-ascii 50)))
  (map-get? students { school: school, student-id: student-id })
)

;; Get attendance record
(define-read-only (get-attendance-record (school principal) (student-id (string-ascii 50)) (date uint))
  (map-get? attendance-records { school: school, student-id: student-id, date: date })
)

;; Get school daily statistics
(define-read-only (get-school-stats (school principal) (date uint))
  (map-get? school-stats { school: school, date: date })
)

;; Calculate student attendance rate
(define-read-only (get-student-attendance-rate (school principal) (student-id (string-ascii 50)))
  (match (map-get? students { school: school, student-id: student-id })
    student-data
    (if (> (get total-school-days student-data) u0)
      (ok (/ (* (get total-attendance-days student-data) u100) (get total-school-days student-data)))
      (ok u0)
    )
    ERR-STUDENT-NOT-FOUND
  )
)

;; Get system statistics
(define-read-only (get-system-stats)
  {
    total-schools: (var-get total-schools),
    total-students: (var-get total-students),
    total-attendance-records: (var-get total-attendance-records)
  }
)

;; Check if school is active
(define-read-only (is-school-active (school principal))
  (match (map-get? schools school)
    school-data (get is-active school-data)
    false
  )
)

;; Check if student is active
(define-read-only (is-student-active (school principal) (student-id (string-ascii 50)))
  (match (map-get? students { school: school, student-id: student-id })
    student-data (get is-active student-data)
    false
  )
)

;; Private helper functions

;; Update student streak
(define-private (update-student-streak (school principal) (student-id (string-ascii 50)) (date uint) (is-present bool))
  (match (map-get? students { school: school, student-id: student-id })
    student-data
    (let
      (
        (last-date (get last-attendance-date student-data))
        (current-streak (get current-streak student-data))
        (longest-streak (get longest-streak student-data))
        (new-streak (if (and is-present (is-eq (+ last-date u1) date))
                     (+ current-streak u1)
                     (if is-present u1 u0)))
        (new-longest (if (> new-streak longest-streak) new-streak longest-streak))
      )
      (map-set students
        { school: school, student-id: student-id }
        (merge student-data
          {
            current-streak: new-streak,
            longest-streak: new-longest,
            last-attendance-date: date
          }
        )
      )
    )
    false
  )
)

;; Update daily school statistics
(define-private (update-school-daily-stats (school principal) (date uint))
  (let
    (
      (school-data (unwrap-panic (map-get? schools school)))
      (total-enrolled (get total-students school-data))
    )
    ;; This is a simplified version - in production, would calculate actual stats
    (map-set school-stats
      { school: school, date: date }
      {
        total-enrolled: total-enrolled,
        students-present: u0, ;; Would be calculated from attendance records
        students-absent: u0,
        students-late: u0,
        attendance-rate: u0
      }
    )
  )
)

;; Public functions

;; Register a new school
(define-public (register-school
  (school principal)
  (name (string-ascii 100))
  (address (string-ascii 200))
  (district (string-ascii 100))
  (principal-name (string-ascii 100))
  (grade-levels uint)
)
  (begin
    ;; Only system admins can register schools
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    
    ;; Validate input
    (asserts! (> (len name) u0) ERR-INVALID-INPUT)
    (asserts! (> (len address) u0) ERR-INVALID-INPUT)
    (asserts! (> (len district) u0) ERR-INVALID-INPUT)
    (asserts! (> (len principal-name) u0) ERR-INVALID-INPUT)
    (asserts! (> grade-levels u0) ERR-INVALID-INPUT)
    
    ;; Check if school already exists
    (asserts! (is-none (map-get? schools school)) ERR-SCHOOL-EXISTS)
    
    ;; Register school
    (map-set schools school
      {
        name: name,
        address: address,
        district: district,
        principal-name: principal-name,
        registration-date: stacks-block-height,
        is-active: true,
        total-students: u0,
        grade-levels: grade-levels
      }
    )
    
    ;; Add school principal as admin
    (map-set school-admins { school: school, admin: school } true)
    
    ;; Update system stats
    (var-set total-schools (+ (var-get total-schools) u1))
    
    (ok true)
  )
)

;; Enroll a student in a school
(define-public (enroll-student
  (school principal)
  (student-id (string-ascii 50))
  (name (string-ascii 100))
  (grade-level uint)
)
  (begin
    ;; Only school admins can enroll students
    (asserts! (is-school-admin tx-sender school) ERR-NOT-AUTHORIZED)
    
    ;; Validate input
    (asserts! (> (len student-id) u0) ERR-INVALID-INPUT)
    (asserts! (> (len name) u0) ERR-INVALID-INPUT)
    (asserts! (and (>= grade-level GRADE-ELEMENTARY) (<= grade-level GRADE-HIGH)) ERR-INVALID-INPUT)
    
    ;; Check if school exists and is active
    (asserts! (is-school-active school) ERR-SCHOOL-NOT-FOUND)
    
    ;; Check if student already exists
    (asserts! (is-none (map-get? students { school: school, student-id: student-id })) ERR-STUDENT-EXISTS)
    
    ;; Enroll student
    (map-set students
      { school: school, student-id: student-id }
      {
        name: name,
        grade-level: grade-level,
        enrollment-date: stacks-block-height,
        is-active: true,
        total-attendance-days: u0,
        total-school-days: u0,
        current-streak: u0,
        longest-streak: u0,
        last-attendance-date: u0
      }
    )
    
    ;; Update school student count
    (match (map-get? schools school)
      school-data
      (map-set schools school
        (merge school-data { total-students: (+ (get total-students school-data) u1) })
      )
      false
    )
    
    ;; Update system stats
    (var-set total-students (+ (var-get total-students) u1))
    
    (ok true)
  )
)

;; Record daily attendance
(define-public (record-attendance
  (school principal)
  (student-id (string-ascii 50))
  (date uint)
  (status uint)
  (notes (string-ascii 200))
)
  (begin
    ;; Only school admins can record attendance
    (asserts! (is-school-admin tx-sender school) ERR-NOT-AUTHORIZED)
    
    ;; Validate input
    (asserts! (> date u0) ERR-INVALID-DATE)
    (asserts! (and (>= status ATTENDANCE-PRESENT) (<= status ATTENDANCE-EXCUSED)) ERR-INVALID-INPUT)
    
    ;; Check if school and student exist and are active
    (asserts! (is-school-active school) ERR-SCHOOL-INACTIVE)
    (asserts! (is-student-active school student-id) ERR-STUDENT-INACTIVE)
    
    ;; Check if attendance already recorded for this date
    (asserts! (is-none (map-get? attendance-records { school: school, student-id: student-id, date: date })) ERR-ATTENDANCE-EXISTS)
    
    ;; Record attendance
    (map-set attendance-records
      { school: school, student-id: student-id, date: date }
      {
        status: status,
        timestamp: stacks-block-height,
        notes: notes,
        recorded-by: tx-sender
      }
    )
    
    ;; Update student statistics
    (match (map-get? students { school: school, student-id: student-id })
      student-data
      (let
        (
          (is-present (or (is-eq status ATTENDANCE-PRESENT) (is-eq status ATTENDANCE-LATE)))
          (new-attendance-days (if is-present (+ (get total-attendance-days student-data) u1) (get total-attendance-days student-data)))
          (new-school-days (+ (get total-school-days student-data) u1))
        )
        (map-set students
          { school: school, student-id: student-id }
          (merge student-data
            {
              total-attendance-days: new-attendance-days,
              total-school-days: new-school-days
            }
          )
        )
        
        ;; Update streak
        (update-student-streak school student-id date is-present)
      )
      false
    )
    
    ;; Update daily school statistics
    (update-school-daily-stats school date)
    
    ;; Update system stats
    (var-set total-attendance-records (+ (var-get total-attendance-records) u1))
    
    (ok true)
  )
)

;; Add school administrator
(define-public (add-school-admin (school principal) (admin principal))
  (begin
    ;; Only system admins or existing school admins can add school admins
    (asserts! (is-school-admin tx-sender school) ERR-NOT-AUTHORIZED)
    
    ;; Check if school exists
    (asserts! (is-school-active school) ERR-SCHOOL-NOT-FOUND)
    
    ;; Add school admin
    (map-set school-admins { school: school, admin: admin } true)
    
    (ok true)
  )
)

;; Remove school administrator
(define-public (remove-school-admin (school principal) (admin principal))
  (begin
    ;; Only system admins can remove school admins
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    
    ;; Cannot remove school principal (the school itself)
    (asserts! (not (is-eq admin school)) ERR-INVALID-INPUT)
    
    ;; Remove school admin
    (map-delete school-admins { school: school, admin: admin })
    
    (ok true)
  )
)

;; Update student status
(define-public (update-student-status
  (school principal)
  (student-id (string-ascii 50))
  (is-active bool)
)
  (begin
    ;; Only school admins can update student status
    (asserts! (is-school-admin tx-sender school) ERR-NOT-AUTHORIZED)
    
    ;; Update student status
    (match (map-get? students { school: school, student-id: student-id })
      student-data
      (begin
        (map-set students
          { school: school, student-id: student-id }
          (merge student-data { is-active: is-active })
        )
        (ok true)
      )
      ERR-STUDENT-NOT-FOUND
    )
  )
)

;; Add system administrator
(define-public (add-admin (new-admin principal))
  (begin
    ;; Only contract owner can add system admins
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    ;; Add admin
    (map-set admins new-admin true)
    
    (ok true)
  )
)

;; Remove system administrator
(define-public (remove-admin (admin principal))
  (begin
    ;; Only contract owner can remove system admins
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    ;; Cannot remove contract owner
    (asserts! (not (is-eq admin CONTRACT-OWNER)) ERR-INVALID-INPUT)
    
    ;; Remove admin
    (map-delete admins admin)
    
    (ok true)
  )
)

;; title: attendance-registry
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

