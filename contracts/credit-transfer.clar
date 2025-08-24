;; Credit Transfer Management Contract
;; Manages course equivalency and credit transfers between universities

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-STUDENT-NOT-FOUND (err u101))
(define-constant ERR-UNIVERSITY-NOT-FOUND (err u102))
(define-constant ERR-INVALID-CREDITS (err u103))
(define-constant ERR-TRANSFER-EXISTS (err u104))
(define-constant ERR-INVALID-INPUT (err u105))

;; Data Variables
(define-data-var next-student-id uint u1)
(define-data-var next-university-id uint u1)
(define-data-var next-transfer-id uint u1)

;; Data Maps
(define-map students
  { student-id: uint }
  {
    name: (string-ascii 100),
    home-university: uint,
    host-university: uint,
    total-credits: uint,
    gpa: uint,
    status: (string-ascii 20),
    created-at: uint
  }
)

(define-map universities
  { university-id: uint }
  {
    name: (string-ascii 100),
    country: (string-ascii 50),
    contact-principal: principal,
    max-exchange-students: uint,
    current-students: uint,
    active: bool
  }
)

(define-map credit-transfers
  { transfer-id: uint }
  {
    student-id: uint,
    from-university: uint,
    to-university: uint,
    course-code: (string-ascii 20),
    course-name: (string-ascii 100),
    credits: uint,
    grade: (string-ascii 5),
    equivalent-course: (string-ascii 20),
    status: (string-ascii 20),
    approved-by: (optional principal),
    created-at: uint
  }
)

(define-map course-equivalencies
  { from-university: uint, course-code: (string-ascii 20), to-university: uint }
  {
    equivalent-course: (string-ascii 20),
    credit-ratio: uint,
    approved: bool,
    approved-by: principal
  }
)

;; Authorization check
(define-private (is-authorized (university-id uint))
  (let ((university (unwrap! (map-get? universities { university-id: university-id }) false)))
    (is-eq tx-sender (get contact-principal university))
  )
)

;; Register a new university
(define-public (register-university (name (string-ascii 100)) (country (string-ascii 50)) (max-students uint))
  (let ((university-id (var-get next-university-id)))
    (asserts! (> (len name) u0) ERR-INVALID-INPUT)
    (asserts! (> (len country) u0) ERR-INVALID-INPUT)
    (asserts! (> max-students u0) ERR-INVALID-INPUT)

    (map-set universities
      { university-id: university-id }
      {
        name: name,
        country: country,
        contact-principal: tx-sender,
        max-exchange-students: max-students,
        current-students: u0,
        active: true
      }
    )
    (var-set next-university-id (+ university-id u1))
    (ok university-id)
  )
)

;; Register a new student
(define-public (register-student (name (string-ascii 100)) (home-university uint) (host-university uint) (gpa uint))
  (let ((student-id (var-get next-student-id)))
    (asserts! (> (len name) u0) ERR-INVALID-INPUT)
    (asserts! (is-some (map-get? universities { university-id: home-university })) ERR-UNIVERSITY-NOT-FOUND)
    (asserts! (is-some (map-get? universities { university-id: host-university })) ERR-UNIVERSITY-NOT-FOUND)
    (asserts! (and (>= gpa u0) (<= gpa u400)) ERR-INVALID-INPUT)
    (asserts! (is-authorized home-university) ERR-NOT-AUTHORIZED)

    (map-set students
      { student-id: student-id }
      {
        name: name,
        home-university: home-university,
        host-university: host-university,
        total-credits: u0,
        gpa: gpa,
        status: "enrolled",
        created-at: block-height
      }
    )
    (var-set next-student-id (+ student-id u1))
    (ok student-id)
  )
)

;; Create course equivalency mapping
(define-public (create-equivalency (from-uni uint) (course-code (string-ascii 20)) (to-uni uint) (equivalent-course (string-ascii 20)) (credit-ratio uint))
  (begin
    (asserts! (> (len course-code) u0) ERR-INVALID-INPUT)
    (asserts! (> (len equivalent-course) u0) ERR-INVALID-INPUT)
    (asserts! (> credit-ratio u0) ERR-INVALID-INPUT)
    (asserts! (is-authorized from-uni) ERR-NOT-AUTHORIZED)

    (map-set course-equivalencies
      { from-university: from-uni, course-code: course-code, to-university: to-uni }
      {
        equivalent-course: equivalent-course,
        credit-ratio: credit-ratio,
        approved: true,
        approved-by: tx-sender
      }
    )
    (ok true)
  )
)

;; Submit credit transfer request
(define-public (submit-credit-transfer (student-id uint) (course-code (string-ascii 20)) (course-name (string-ascii 100)) (credits uint) (grade (string-ascii 5)))
  (let (
    (transfer-id (var-get next-transfer-id))
    (student (unwrap! (map-get? students { student-id: student-id }) ERR-STUDENT-NOT-FOUND))
  )
    (asserts! (> (len course-code) u0) ERR-INVALID-INPUT)
    (asserts! (> (len course-name) u0) ERR-INVALID-INPUT)
    (asserts! (and (> credits u0) (<= credits u10)) ERR-INVALID-CREDITS)
    (asserts! (> (len grade) u0) ERR-INVALID-INPUT)

    (map-set credit-transfers
      { transfer-id: transfer-id }
      {
        student-id: student-id,
        from-university: (get host-university student),
        to-university: (get home-university student),
        course-code: course-code,
        course-name: course-name,
        credits: credits,
        grade: grade,
        equivalent-course: "",
        status: "pending",
        approved-by: none,
        created-at: block-height
      }
    )
    (var-set next-transfer-id (+ transfer-id u1))
    (ok transfer-id)
  )
)

;; Approve credit transfer
(define-public (approve-credit-transfer (transfer-id uint) (equivalent-course (string-ascii 20)))
  (let ((transfer (unwrap! (map-get? credit-transfers { transfer-id: transfer-id }) ERR-INVALID-INPUT)))
    (asserts! (> (len equivalent-course) u0) ERR-INVALID-INPUT)
    (asserts! (is-authorized (get to-university transfer)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status transfer) "pending") ERR-INVALID-INPUT)

    (map-set credit-transfers
      { transfer-id: transfer-id }
      (merge transfer {
        equivalent-course: equivalent-course,
        status: "approved",
        approved-by: (some tx-sender)
      })
    )

    ;; Update student's total credits
    (let ((student (unwrap! (map-get? students { student-id: (get student-id transfer) }) ERR-STUDENT-NOT-FOUND)))
      (map-set students
        { student-id: (get student-id transfer) }
        (merge student {
          total-credits: (+ (get total-credits student) (get credits transfer))
        })
      )
    )
    (ok true)
  )
)

;; Read-only functions
(define-read-only (get-student (student-id uint))
  (map-get? students { student-id: student-id })
)

(define-read-only (get-university (university-id uint))
  (map-get? universities { university-id: university-id })
)

(define-read-only (get-credit-transfer (transfer-id uint))
  (map-get? credit-transfers { transfer-id: transfer-id })
)

(define-read-only (get-course-equivalency (from-uni uint) (course-code (string-ascii 20)) (to-uni uint))
  (map-get? course-equivalencies { from-university: from-uni, course-code: course-code, to-university: to-uni })
)
