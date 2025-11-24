;; title: InstantSwap
;; version: 1.0.0
;; summary: Cross-chain AMM pool for atomic sBTC to STX conversions
;; description: Provides tokenized liquidity for seamless on-chain asset bridging between Bitcoin and Stacks

;; traits
;;

;; token definitions
;; Define fungible token for liquidity pool shares
(define-fungible-token instant-swap-lp)

;; constants
;;
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-insufficient-balance (err u101))
(define-constant err-invalid-amount (err u102))
(define-constant err-slippage-too-high (err u103))
(define-constant err-insufficient-liquidity (err u104))
(define-constant err-zero-amount (err u105))
(define-constant err-pool-not-initialized (err u106))
(define-constant err-pool-already-initialized (err u107))
(define-constant err-invalid-ratio (err u108))

;; Fee is 0.3% (30 basis points out of 10000)
(define-constant fee-basis-points u30)
(define-constant basis-points-divisor u10000)

;; Minimum liquidity locked forever to prevent division by zero
(define-constant minimum-liquidity u1000)

;; data vars
;;
(define-data-var pool-stx-balance uint u0)
(define-data-var pool-sbtc-balance uint u0)
(define-data-var pool-initialized bool false)

;; data maps
;;

;; public functions
;;

;; Initialize the liquidity pool with initial STX and sBTC
;; @param stx-amount: Amount of STX to deposit
;; @param sbtc-amount: Amount of sBTC to deposit
;; @returns (response uint uint): LP tokens minted to sender
(define-public (initialize-pool (stx-amount uint) (sbtc-amount uint))
    (let
        (
            (sender tx-sender)
            (initial-liquidity (sqrt-helper (* stx-amount sbtc-amount)))
        )
        ;; Verify pool is not already initialized
        (asserts! (not (var-get pool-initialized)) err-pool-already-initialized)

        ;; Verify amounts are valid
        (asserts! (> stx-amount u0) err-zero-amount)
        (asserts! (> sbtc-amount u0) err-zero-amount)
        (asserts! (>= initial-liquidity minimum-liquidity) err-invalid-amount)

        ;; Transfer STX from sender to contract
        (try! (stx-transfer? stx-amount sender (as-contract tx-sender)))

        ;; Note: In production, you'd integrate with actual sBTC token contract
        ;; For now, we track the balance internally

        ;; Update pool balances
        (var-set pool-stx-balance stx-amount)
        (var-set pool-sbtc-balance sbtc-amount)
        (var-set pool-initialized true)

        ;; Mint LP tokens (minus minimum liquidity locked)
        (try! (ft-mint? instant-swap-lp (- initial-liquidity minimum-liquidity) sender))

        (ok initial-liquidity)
    )
)

;; Add liquidity to the pool
;; @param stx-amount: Amount of STX to add
;; @param sbtc-amount: Amount of sBTC to add
;; @param min-lp-tokens: Minimum LP tokens expected (slippage protection)
;; @returns (response uint uint): LP tokens minted
(define-public (add-liquidity (stx-amount uint) (sbtc-amount uint) (min-lp-tokens uint))
    (let
        (
            (sender tx-sender)
            (current-stx (var-get pool-stx-balance))
            (current-sbtc (var-get pool-sbtc-balance))
            (total-supply (ft-get-supply instant-swap-lp))
            (lp-tokens-to-mint (if (is-eq total-supply u0)
                (sqrt-helper (* stx-amount sbtc-amount))
                (min
                    (/ (* stx-amount total-supply) current-stx)
                    (/ (* sbtc-amount total-supply) current-sbtc)
                )
            ))
        )
        ;; Verify pool is initialized
        (asserts! (var-get pool-initialized) err-pool-not-initialized)

        ;; Verify amounts
        (asserts! (> stx-amount u0) err-zero-amount)
        (asserts! (> sbtc-amount u0) err-zero-amount)
        (asserts! (>= lp-tokens-to-mint min-lp-tokens) err-slippage-too-high)

        ;; Transfer STX from sender to contract
        (try! (stx-transfer? stx-amount sender (as-contract tx-sender)))

        ;; Update pool balances
        (var-set pool-stx-balance (+ current-stx stx-amount))
        (var-set pool-sbtc-balance (+ current-sbtc sbtc-amount))

        ;; Mint LP tokens
        (try! (ft-mint? instant-swap-lp lp-tokens-to-mint sender))

        (ok lp-tokens-to-mint)
    )
)

;; Remove liquidity from the pool
;; @param lp-tokens: Amount of LP tokens to burn
;; @param min-stx: Minimum STX expected (slippage protection)
;; @param min-sbtc: Minimum sBTC expected (slippage protection)
;; @returns (response {stx: uint, sbtc: uint} uint): Amounts returned
(define-public (remove-liquidity (lp-tokens uint) (min-stx uint) (min-sbtc uint))
    (let
        (
            (sender tx-sender)
            (current-stx (var-get pool-stx-balance))
            (current-sbtc (var-get pool-sbtc-balance))
            (total-supply (ft-get-supply instant-swap-lp))
            (stx-amount (/ (* lp-tokens current-stx) total-supply))
            (sbtc-amount (/ (* lp-tokens current-sbtc) total-supply))
        )
        ;; Verify pool is initialized
        (asserts! (var-get pool-initialized) err-pool-not-initialized)

        ;; Verify amounts
        (asserts! (> lp-tokens u0) err-zero-amount)
        (asserts! (>= stx-amount min-stx) err-slippage-too-high)
        (asserts! (>= sbtc-amount min-sbtc) err-slippage-too-high)

        ;; Burn LP tokens
        (try! (ft-burn? instant-swap-lp lp-tokens sender))

        ;; Update pool balances
        (var-set pool-stx-balance (- current-stx stx-amount))
        (var-set pool-sbtc-balance (- current-sbtc sbtc-amount))

        ;; Transfer STX back to sender
        (try! (as-contract (stx-transfer? stx-amount tx-sender sender)))

        (ok {stx: stx-amount, sbtc: sbtc-amount})
    )
)

;; Swap STX for sBTC
;; @param stx-amount: Amount of STX to swap
;; @param min-sbtc-out: Minimum sBTC expected (slippage protection)
;; @returns (response uint uint): Amount of sBTC received
(define-public (swap-stx-for-sbtc (stx-amount uint) (min-sbtc-out uint))
    (let
        (
            (sender tx-sender)
            (current-stx (var-get pool-stx-balance))
            (current-sbtc (var-get pool-sbtc-balance))
            (stx-after-fee (- stx-amount (/ (* stx-amount fee-basis-points) basis-points-divisor)))
            (sbtc-out (get-amount-out stx-after-fee current-stx current-sbtc))
        )
        ;; Verify pool is initialized
        (asserts! (var-get pool-initialized) err-pool-not-initialized)

        ;; Verify amounts
        (asserts! (> stx-amount u0) err-zero-amount)
        (asserts! (> sbtc-out u0) err-insufficient-liquidity)
        (asserts! (>= sbtc-out min-sbtc-out) err-slippage-too-high)

        ;; Transfer STX from sender to contract
        (try! (stx-transfer? stx-amount sender (as-contract tx-sender)))

        ;; Update pool balances
        (var-set pool-stx-balance (+ current-stx stx-amount))
        (var-set pool-sbtc-balance (- current-sbtc sbtc-out))

        (ok sbtc-out)
    )
)

;; Swap sBTC for STX
;; @param sbtc-amount: Amount of sBTC to swap
;; @param min-stx-out: Minimum STX expected (slippage protection)
;; @returns (response uint uint): Amount of STX received
(define-public (swap-sbtc-for-stx (sbtc-amount uint) (min-stx-out uint))
    (let
        (
            (sender tx-sender)
            (current-stx (var-get pool-stx-balance))
            (current-sbtc (var-get pool-sbtc-balance))
            (sbtc-after-fee (- sbtc-amount (/ (* sbtc-amount fee-basis-points) basis-points-divisor)))
            (stx-out (get-amount-out sbtc-after-fee current-sbtc current-stx))
        )
        ;; Verify pool is initialized
        (asserts! (var-get pool-initialized) err-pool-not-initialized)

        ;; Verify amounts
        (asserts! (> sbtc-amount u0) err-zero-amount)
        (asserts! (> stx-out u0) err-insufficient-liquidity)
        (asserts! (>= stx-out min-stx-out) err-slippage-too-high)

        ;; Note: In production, integrate with actual sBTC token contract transfer

        ;; Update pool balances
        (var-set pool-sbtc-balance (+ current-sbtc sbtc-amount))
        (var-set pool-stx-balance (- current-stx stx-out))

        ;; Transfer STX to sender
        (try! (as-contract (stx-transfer? stx-out tx-sender sender)))

        (ok stx-out)
    )
)

;; read only functions
;;

;; Get pool information
;; @returns (response {stx: uint, sbtc: uint, total-supply: uint, initialized: bool} uint)
(define-read-only (get-pool-info)
    (ok {
        stx: (var-get pool-stx-balance),
        sbtc: (var-get pool-sbtc-balance),
        total-supply: (ft-get-supply instant-swap-lp),
        initialized: (var-get pool-initialized)
    })
)

;; Get quote for swapping STX to sBTC
;; @param stx-amount: Amount of STX to swap
;; @returns (response uint uint): Expected sBTC output
(define-read-only (get-stx-to-sbtc-quote (stx-amount uint))
    (let
        (
            (current-stx (var-get pool-stx-balance))
            (current-sbtc (var-get pool-sbtc-balance))
            (stx-after-fee (- stx-amount (/ (* stx-amount fee-basis-points) basis-points-divisor)))
        )
        (ok (get-amount-out stx-after-fee current-stx current-sbtc))
    )
)

;; Get quote for swapping sBTC to STX
;; @param sbtc-amount: Amount of sBTC to swap
;; @returns (response uint uint): Expected STX output
(define-read-only (get-sbtc-to-stx-quote (sbtc-amount uint))
    (let
        (
            (current-stx (var-get pool-stx-balance))
            (current-sbtc (var-get pool-sbtc-balance))
            (sbtc-after-fee (- sbtc-amount (/ (* sbtc-amount fee-basis-points) basis-points-divisor)))
        )
        (ok (get-amount-out sbtc-after-fee current-sbtc current-stx))
    )
)

;; Get LP token balance for an address
;; @param account: Address to check
;; @returns (response uint uint): LP token balance
(define-read-only (get-lp-balance (account principal))
    (ok (ft-get-balance instant-swap-lp account))
)

;; Get share of pool for LP tokens
;; @param lp-tokens: Amount of LP tokens
;; @returns (response {stx: uint, sbtc: uint} uint): Share of pool
(define-read-only (get-pool-share (lp-tokens uint))
    (let
        (
            (current-stx (var-get pool-stx-balance))
            (current-sbtc (var-get pool-sbtc-balance))
            (total-supply (ft-get-supply instant-swap-lp))
        )
        (if (is-eq total-supply u0)
            (ok {stx: u0, sbtc: u0})
            (ok {
                stx: (/ (* lp-tokens current-stx) total-supply),
                sbtc: (/ (* lp-tokens current-sbtc) total-supply)
            })
        )
    )
)

;; private functions
;;

;; Get minimum of two uints
;; @param a: First uint
;; @param b: Second uint
;; @returns uint: Minimum value
(define-private (min (a uint) (b uint))
    (if (< a b) a b)
)

;; Calculate output amount using constant product formula (x * y = k)
;; @param amount-in: Input amount (after fees)
;; @param reserve-in: Input token reserve
;; @param reserve-out: Output token reserve
;; @returns uint: Output amount
(define-private (get-amount-out (amount-in uint) (reserve-in uint) (reserve-out uint))
    (let
        (
            (numerator (* amount-in reserve-out))
            (denominator (+ reserve-in amount-in))
        )
        (if (or (is-eq reserve-in u0) (is-eq reserve-out u0))
            u0
            (/ numerator denominator)
        )
    )
)

;; Calculate square root using iterative approximation (for LP token calculation)
;; Uses Newton's method with fixed iterations
;; @param n: Number to find square root of
;; @returns uint: Square root approximation
(define-private (sqrt-helper (n uint))
    (if (<= n u1)
        n
        (let ((initial-guess (/ n u2)))
            (get result (fold sqrt-refine
                (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10 u11 u12 u13 u14 u15 u16)
                {n: n, result: initial-guess}
            ))
        )
    )
)

;; Refine square root approximation using Newton's method
;; @param i: Iteration index (unused but required for fold)
;; @param acc: Accumulator with n and current result
;; @returns tuple: Updated accumulator
(define-private (sqrt-refine (i uint) (acc {n: uint, result: uint}))
    (let
        (
            (n (get n acc))
            (x (get result acc))
            (next-x (/ (+ x (/ n x)) u2))
        )
        (if (>= next-x x)
            acc
            {n: n, result: next-x}
        )
    )
)
