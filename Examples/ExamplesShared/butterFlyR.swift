/**
 * A CORDIC butterfly with rounded shifts (used by Cordic3; butterFly.swift, used by Cordic2, truncates).
 */

import TwosCmplt
import SharedTypes
import Foundation

/**
 * struct butterFlyR
 * One CORDIC stage: rotates (X, Y) by +-atan(2^-k) and updates the residual angle Z.
 * The shifted terms are rounded, (V + 2^(k-1)) >> k, instead of truncated; in hardware the
 * added bit is the adder's carry-in, so the rounding costs no extra adder.
 */
public struct butterFlyR {
    public var rotate: TwoCmplt = TwoCmplt(0, nbits: 22, signed: false)
    public var k: Int
    let half: Int

    /**
     * - Parameter rotate: the stage angle atan(2^-k) in units of Z
     * - Parameter index: the shift k
     */
    public init(rotate: Int, index: Int) {
        self.rotate.value = rotate
        self.k = index
        self.half = 1 << (index - 1)
    }

    public mutating func update (
        X: TwoCmplt, Y: TwoCmplt, Z: TwoCmplt) ->
            (TwoCmplt, TwoCmplt, TwoCmplt) {
        let Xout: TwoCmplt
        let Yout: TwoCmplt
        let Zout: TwoCmplt

        let sign = Z.selBits(n1: 19, n2: 19).toInt()
        let k = self.k
        let Ysh = (Y + self.half) >> k
        let Xsh = (X + self.half) >> k
        if sign == 0 {
            Xout = X - Ysh
            Yout = Y + Xsh
            Zout = Z - self.rotate
        } else {
            Xout = X + Ysh
            Yout = Y - Xsh
            Zout = Z + self.rotate
        }
    return (Xout, Yout, Zout)
    }
}
