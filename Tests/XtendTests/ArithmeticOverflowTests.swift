//
//  ArithmeticOverflowTests.swift
//  XtendTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import Testing

@testable import Xtend

/// Verifies that Xtend integer arithmetic, conversions and range boundaries behave
/// deterministically across debug, release and unchecked optimisation levels.
@Suite("Xtend deterministic arithmetic overflow")
struct ArithmeticOverflowTests {
    private static let source = """
        class Arithmetic {
            def add(int a, int b) { a + b }
            def sub(int a, int b) { a - b }
            def mul(int a, int b) { a * b }
            def div(int a, int b) { a / b }
            def rem(int a, int b) { a % b }
            def neg(int a) { -a }
            def absVal(int a) { Math::abs(a) }
            def castInt(double x) { x as int }
            def toIntValue(double x) { x.intValue }
            def roundVal(double x) { Math::round(x) }
            def exclusiveUp(int a, int b) { (a ..< b).size }
            def exclusiveDown(int a, int b) { (a >.. b).size }
            def exclusiveDownText(int a, int b) { (a >.. b).toString }
            def exclusiveUpText(int a, int b) { (a ..< b).toString }
            def exclusiveDownContains(int a, int b, int x) { (a >.. b).contains(x) }
            def exclusiveDownLoopCount(int a, int b) {
                var n = 0
                for (i : a >.. b) { n = n + 1 }
                n
            }
        }
        """

    /// The power of two just above `Int.max`.
    ///
    /// It is the smallest real number above the whole-number range on every integer width, and
    /// it is exactly representable as a `Double`.
    private static let integerUpperBound = Double(sign: .plus, exponent: Int.bitWidth - 1, significand: 1)

    /// The largest integral real number inside the whole-number range.
    private static let largestIntegralInside = integerUpperBound.nextDown.rounded(.down)

    /// The largest real number below `Int.min` whose whole part lies outside the whole-number range.
    private static let largestBelowRange = Swift.min(-integerUpperBound - 1, (-integerUpperBound).nextDown)

    @inline(never)
    private func call(_ method: String, _ arguments: [XtendHostValue]) async throws -> XtendHostValue {
        try await XtendTestSupport.call(Self.source, method, of: "Arithmetic", arguments: arguments)
    }

    private func expectInt(_ value: XtendHostValue, equals expected: Int, sourceLocation: SourceLocation = #_sourceLocation) {
        guard case .int(let actual) = value else {
            Issue.record("Expected .int(\(expected)), got \(value)", sourceLocation: sourceLocation)
            return
        }
        #expect(actual == expected, sourceLocation: sourceLocation)
    }

    @Test("Integer wrapping operators and division/remainder follow Java two's-complement semantics")
    func integerBoundaryOperations() async throws {
        expectInt(try await call("add", [.int(Int.max), .int(1)]), equals: Int.min)
        expectInt(try await call("sub", [.int(Int.min), .int(1)]), equals: Int.max)
        expectInt(try await call("mul", [.int(Int.min), .int(-1)]), equals: Int.min)
        expectInt(try await call("neg", [.int(Int.min)]), equals: Int.min)
        expectInt(try await call("div", [.int(Int.min), .int(-1)]), equals: Int.min)
        expectInt(try await call("rem", [.int(Int.min), .int(-1)]), equals: 0)
        expectInt(try await call("absVal", [.int(Int.min)]), equals: Int.min)
        expectInt(try await call("absVal", [.int(-Int.max)]), equals: Int.max)
    }

    @Test("Double-to-integer conversions clamp and handle NaN as Java does")
    func doubleToIntegerBoundaries() async throws {
        let cases: [(Double, Int)] = [
            (Double.nan, 0),
            (Double.infinity, Int.max),
            (-Double.infinity, Int.min),
            (1e30, Int.max),
            (-1e30, Int.min),
            (Self.integerUpperBound, Int.max),
            (Self.largestIntegralInside, Int(Self.largestIntegralInside)),
            (Double(Int.min), Int.min),
            (Self.largestBelowRange, Int.min),
            (3.7, 3),
            (-3.7, -3),
        ]
        for (input, expected) in cases {
            expectInt(try await call("castInt", [.double(input)]), equals: expected)
            expectInt(try await call("toIntValue", [.double(input)]), equals: expected)
        }
    }

    @Test("Math::round handles NaN, infinities and out-of-range doubles as Java does")
    func mathRoundBoundaries() async throws {
        let cases: [(Double, Int)] = [
            (Double.nan, 0),
            (Double.infinity, Int.max),
            (-Double.infinity, Int.min),
            (1e30, Int.max),
            (-1e30, Int.min),
            (Self.integerUpperBound, Int.max),
            (Self.largestIntegralInside, Int(Self.largestIntegralInside)),
            (Double(Int.min), Int.min),
            (Self.largestBelowRange, Int.min),
            (2.5, 3),
            (-2.5, -2),
        ]
        for (input, expected) in cases {
            expectInt(try await call("roundVal", [.double(input)]), equals: expected)
        }
    }

    @Test("Exclusive range bounds at Int.min and Int.max behave consistently as empty ranges")
    func exclusiveRangeBoundaries() async throws {
        expectInt(try await call("exclusiveUp", [.int(0), .int(Int.min)]), equals: 0)
        expectInt(try await call("exclusiveDown", [.int(Int.min), .int(Int.min)]), equals: 0)
        expectInt(try await call("exclusiveDownLoopCount", [.int(Int.min), .int(Int.min)]), equals: 0)
        let ordinaryEmptyText = try await call("exclusiveUpText", [.int(5), .int(5)])
        let overflowEmptyText = try await call("exclusiveDownText", [.int(Int.min), .int(Int.min)])
        #expect(XtendTestSupport.text(ordinaryEmptyText) == "[]")
        #expect(XtendTestSupport.text(overflowEmptyText) == "[]")
        for probe in [0, 1, Int.min, Int.max] {
            let contains = try await call("exclusiveDownContains", [.int(Int.min), .int(Int.min), .int(probe)])
            guard case .bool(let flag) = contains else {
                Issue.record("Expected .bool(false), got \(contains)")
                return
            }
            #expect(flag == false)
        }
        #expect(XtendRange.empty.elements.isEmpty)
        #expect(XtendRange(start: Int.max, end: Int.max, isInclusive: false, isDescending: true).elements.isEmpty)
    }
}
