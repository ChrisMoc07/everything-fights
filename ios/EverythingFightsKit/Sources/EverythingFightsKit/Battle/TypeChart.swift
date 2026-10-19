import Foundation

/// Which element beats which, for the in-app type chart.
public enum TypeChart {
    public static func rows(_ catalog: Catalog) -> [(attacker: Element, defender: Element, multiplier: Double)] {
        Element.allCases.flatMap { a in
            Element.allCases.map { d in (a, d, catalog.elements.multiplier(attacker: a, defender: d)) }
        }
    }
}
