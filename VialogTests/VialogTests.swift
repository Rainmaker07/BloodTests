import PDFKit
import XCTest
@testable import Vialog

final class CatalogTests: XCTestCase {
    func testEveryCatalogLineIsValid() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "markers", withExtension: "txt"))
        let lines = Catalog.dataLines(try String(contentsOf: url, encoding: .utf8))
        for line in lines { XCTAssertNotNil(Catalog.parseLine(line), line) }
        XCTAssertGreaterThanOrEqual(Catalog.markers.count, 100)
        XCTAssertEqual(Set(Catalog.markers.map(\.id)).count, Catalog.markers.count)
        for marker in Catalog.markers {
            XCTAssertEqual(Set(marker.units.map(\.symbol)).count, marker.units.count, marker.id)
            XCTAssertFalse(marker.info.isEmpty, marker.id)
            if let uk = marker.ukUnit { XCTAssertNotNil(marker.unit(uk), marker.id) }
        }
    }

    func testUnitConversion() throws {
        let ldl = try XCTUnwrap(Catalog.byID["ldl"])
        XCTAssertEqual(try XCTUnwrap(ldl.unit("mmol/L")).fromBase(138), 3.57, accuracy: 0.01)
        let hba1c = try XCTUnwrap(Catalog.byID["hba1c"])
        XCTAssertEqual(try XCTUnwrap(hba1c.unit("mmol/mol")).toBase(48), 6.5, accuracy: 0.05)
        let creatinine = try XCTUnwrap(Catalog.byID["creatinine"])
        XCTAssertEqual(try XCTUnwrap(creatinine.unit("µmol/L")).toBase(88.4), 1.0, accuracy: 0.01)
    }

    func testRangesDependOnSexAndAge() throws {
        let hemoglobin = try XCTUnwrap(Catalog.byID["hemoglobin"])
        XCTAssertEqual(hemoglobin.automaticRange(sex: .male, age: 40), ValueRange(low: 13.5, high: 17.5))
        XCTAssertEqual(hemoglobin.automaticRange(sex: .female, age: 40), ValueRange(low: 12, high: 16))
        XCTAssertNil(hemoglobin.automaticRange(sex: .male, age: 10))
        let ferritin = try XCTUnwrap(Catalog.byID["ferritin"])
        XCTAssertEqual(ferritin.automaticRange(sex: .female, age: 60)?.high, 150)
    }
}

final class NumberTests: XCTestCase {
    func testParsing() {
        XCTAssertEqual(Num.parse("14,8", commaDecimal: true), 14.8)
        XCTAssertEqual(Num.parse("14.8", commaDecimal: true), 14.8)
        XCTAssertEqual(Num.parse("7,500", commaDecimal: false), 7500)
        XCTAssertEqual(Num.parse("0,500", commaDecimal: false), 0.5)
        XCTAssertEqual(Num.parse("2,50,000", commaDecimal: false), 250_000)
        XCTAssertEqual(Num.parse("1.234,5", commaDecimal: true), 1234.5)
        XCTAssertNil(Num.parse("abc", commaDecimal: true))
        XCTAssertNil(Num.parse("", commaDecimal: true))
    }

    func testFormatting() {
        XCTAssertEqual(Num.text(14.8, locale: Locale(identifier: "en_GB")), "14.8")
        XCTAssertEqual(Num.text(14.8, locale: Locale(identifier: "de_DE")), "14,8")
        XCTAssertEqual(Num.text(400, locale: Locale(identifier: "en_GB")), "400")
    }
}

final class EvaluationTests: XCTestCase {
    private let birth = Calendar(identifier: .gregorian).date(from: DateComponents(year: 1988, month: 5, day: 1))!
    private let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 11, day: 4))!

    func testLabRangeBeatsPersonalRangeBeatsAutomatic() throws {
        let marker = try XCTUnwrap(Catalog.byID["ferritin"])
        var profile = Profile(name: "Alex", sex: .male, birthDate: birth)
        var result = LabResult(markerID: "ferritin", value: 22, unit: "ng/mL")
        XCTAssertEqual(Evaluation.of(result, marker: marker, profile: profile, date: date).status, .low)

        profile.ranges["ferritin"] = ValueRange(low: 20, high: 300)
        XCTAssertEqual(Evaluation.of(result, marker: marker, profile: profile, date: date).status, .normal)

        result.labRange = ValueRange(low: 25, high: 300)
        let evaluation = Evaluation.of(result, marker: marker, profile: profile, date: date)
        XCTAssertEqual(evaluation.status, .low)
        XCTAssertEqual(evaluation.origin, .lab)
    }

    func testLabRangeIsConvertedWithItsValue() throws {
        let marker = try XCTUnwrap(Catalog.byID["hemoglobin"])
        let profile = Profile(name: "Sam", sex: .female, birthDate: birth)
        let result = LabResult(markerID: "hemoglobin", value: 130, unit: "g/L", labRange: ValueRange(low: 130, high: 165))
        let evaluation = Evaluation.of(result, marker: marker, profile: profile, date: date)
        XCTAssertEqual(evaluation.value, 13, accuracy: 0.0001)
        XCTAssertEqual(evaluation.status, .normal)
    }

    func testLabRangesAreComparedWithPublishedOnes() throws {
        func check(_ id: String, _ low: Double?, _ high: Double?, _ value: Double, _ sex: Sex = .male) throws -> RangeCheck {
            let marker = try XCTUnwrap(Catalog.byID[id])
            return try XCTUnwrap(RangeCheck.of(lab: ValueRange(low: low, high: high), value: value, marker: marker, sex: sex, age: 38), id)
        }
        let inLine: [(String, Double?, Double?)] = [
            ("wbc", 3.9, 10.2), ("rbc", 4.3, 5.75), ("hemoglobin", 13.5, 17.2), ("hematocrit", 39.5, 50.5), ("mcv", 80, 99), ("mch", 27, 33.5),
            ("mchc", 31.5, 36), ("platelets", 150, 370), ("glucose", nil, 100), ("ast", nil, 50), ("alt", nil, 50), ("ggt", 11, 59),
            ("cholesterol", nil, 190), ("hdl", 40, nil), ("nonhdl", nil, 145), ("ldl", nil, 115), ("triglycerides", nil, 150), ("creatinine", 0.72, 1.25)
        ]
        for (id, low, high) in inLine { XCTAssertTrue(try check(id, low, high, 1).isInLine, id) }

        // A higher upper limit that would hide a raised value by the typical range.
        let alp = try check("alp", 40, 150, 140)
        XCTAssertEqual(alp.differences.map(\.reference), [130])
        XCTAssertTrue(alp.changesStatus)
        XCTAssertEqual(alp.referenceStatus, .high)
        XCTAssertFalse(try check("alp", 40, 150, 90).changesStatus)
        XCTAssertFalse(try check("rdw", 9, 17, 13).isInLine)

        let unit = try XCTUnwrap(Catalog.byID["ldl"]).baseUnit
        let locale = Locale(identifier: "en_GB")
        XCTAssertEqual(try check("ldl", nil, 160, 140).summary(unit: unit, locale: locale),
                       "The lab's upper limit is higher than the ESC/EAS limit of 116 mg/dL. By that limit this result would be: High.")
        XCTAssertEqual(try check("ldl", nil, 115, 100).summary(unit: unit, locale: locale), "Lab range is in line with ESC/EAS limits")
    }

    func testChangingTheMarkerChecksAgain() throws {
        func marker(_ id: String) throws -> Marker { try XCTUnwrap(Catalog.byID[id]) }
        func check(_ draft: DraftResult) throws -> RangeCheck? {
            let result = try XCTUnwrap(draft.result()), found = try marker(draft.markerID)
            return RangeCheck.of(lab: try XCTUnwrap(result.labRange), value: result.value, marker: found, sex: .male, age: 38)
        }
        var draft = DraftResult(ParsedResult(markerID: "glucose_random", value: 78, unit: "mg/dL",
                                             labRange: ValueRange(low: 70, high: 140), warning: "Hard to read"))
        XCTAssertEqual(try check(draft)?.isInLine, true)

        // 140 is fine after a meal, but not as a fasting limit.
        draft.change(to: try marker("glucose"), country: .germany)
        XCTAssertEqual(draft.markerID, "glucose")
        XCTAssertEqual(draft.value, "78")
        XCTAssertEqual(draft.result()?.labRange, ValueRange(low: 70, high: 140))
        XCTAssertEqual(try check(draft)?.differences.map(\.reference), [100])
        XCTAssertEqual(draft.warning, "Hard to read")

        // An unlikely value is flagged, and cleared again once the marker fits.
        draft.warning = nil
        draft.change(to: try marker("bilirubin"), country: .germany)
        XCTAssertEqual(draft.warning, LabParser.unusualValue)
        draft.change(to: try marker("glucose"), country: .germany)
        XCTAssertNil(draft.warning)

        // The unit does not exist for the new marker.
        draft.change(to: try marker("ast"), country: .germany)
        XCTAssertEqual(draft.unit, "U/L")
        XCTAssertEqual(draft.warning, "Check the unit")

        XCTAssertTrue(try marker("glucose").isSimilar(to: try marker("glucose_random")))
        XCTAssertFalse(try marker("glucose").isSimilar(to: try marker("ast")))
    }

    func testWordResultsAreSavedAndRated() throws {
        let profile = Profile(name: "Alex", sex: .male, birthDate: birth)
        func evaluate(_ id: String, _ finding: Finding) throws -> (LabResult, Evaluation) {
            let parsed = ParsedResult(markerID: id, value: 0, unit: "S/CO", finding: finding, hasNumber: false)
            let result = try XCTUnwrap(DraftResult(parsed).result())
            let saved = try JSONDecoder().decode(LabResult.self, from: JSONEncoder().encode(result))
            XCTAssertEqual(saved, result)
            return (saved, .of(saved, marker: try XCTUnwrap(Catalog.byID[id]), profile: profile, date: date))
        }
        let (result, negative) = try evaluate("hiv_screen", .nonReactive)
        XCTAssertEqual(result.isWordOnly, true)
        XCTAssertEqual(negative.status, .normal)
        XCTAssertEqual(negative.text(in: UnitOption(symbol: "S/CO", factor: 1, offset: 0)), "Non-reactive")
        XCTAssertEqual(DraftResult(result).value, "")
        XCTAssertEqual(try evaluate("hiv_screen", .reactive).1.status, .high)
        // Here it can mean protection, so it is not marked as a problem.
        XCTAssertEqual(try evaluate("hbs_ab", .reactive).1.status, .unknown)

        // Tests saved before this existed still open.
        let old = Data(#"{"id":"1","markerID":"ast","value":24,"unit":"U/L","isCalculated":false}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(LabResult.self, from: old).finding)
    }

    func testRangeScale() throws {
        func scale(_ value: Double, _ low: Double?, _ high: Double?) -> RangeScale? {
            RangeScale(Evaluation(value: value, range: ValueRange(low: low, high: high), origin: .lab))
        }
        let cases: [(value: Double, low: Double?, high: Double?, zone: RangeZone)] = [
            (3.4, 3.9, 10.2, .low), (3.9, 3.9, 10.2, .nearLow), (4.4, 4.3, 5.75, .nearLow), (15.3, 13.5, 17.2, .middle),
            (97, 80, 99, .nearHigh), (99, 80, 99, .nearHigh), (120, 80, 99, .high), (1, 80, 99, .low), (9999, 80, 99, .high),
            (84, nil, 100, .middle), (93, nil, 100, .nearHigh), (62, nil, 50, .high), (0, nil, 50, .middle),
            (35, 40, nil, .low), (42, 40, nil, .nearLow), (58, 40, nil, .middle), (500, 40, nil, .middle),
            (0.3, 0, 5, .middle), (6, 0, 5, .high)
        ]
        for test in cases {
            let found = try XCTUnwrap(scale(test.value, test.low, test.high), "\(test)")
            XCTAssertEqual(found.zone, test.zone, "\(test)")
            // The dot is always inside the section that is lit.
            let section = try XCTUnwrap(found.sections.first { $0.zone == found.zone })
            XCTAssertTrue(found.position > section.start && found.position < section.end, "\(test)")
            XCTAssertEqual(found.sections.first?.start, 0)
            XCTAssertEqual(found.sections.last?.end, 1)
            for (left, right) in zip(found.sections, found.sections.dropFirst()) { XCTAssertEqual(left.end, right.start) }
        }
        XCTAssertNil(scale(5, nil, nil))
        XCTAssertNil(scale(5, 5, 5))

        let unit = UnitOption(symbol: "", factor: 1, offset: 0), locale = Locale(identifier: "en_GB")
        func labels(_ scale: RangeScale?) -> [String]? { scale.map { found in found.limits.map { found.limitText($0, unit: unit, locale: locale) } } }
        XCTAssertEqual(labels(scale(6, 3.9, 10.2)), ["3.9", "10.2"])
        XCTAssertEqual(labels(scale(84, nil, 100)), ["< 100"])
        XCTAssertEqual(labels(scale(58, 40, nil)), ["> 40"])
    }

    func testCalculatedValues() throws {
        var test = BloodTest(profileID: UUID(), date: date, country: .germany)
        test.results = [
            LabResult(markerID: "cholesterol", value: 200, unit: "mg/dL"), LabResult(markerID: "hdl", value: 50, unit: "mg/dL"),
            LabResult(markerID: "glucose", value: 90, unit: "mg/dL"), LabResult(markerID: "insulin", value: 9, unit: "mIU/L")
        ]
        XCTAssertEqual(Calculated.results(for: test).map(\.markerID), ["nonhdl"])
        XCTAssertEqual(try XCTUnwrap(Calculated.results(for: test).first).value, 150, accuracy: 0.001)
        test.fasting = true
        XCTAssertEqual(try XCTUnwrap(Calculated.results(for: test).last).value, 2, accuracy: 0.001)
    }
}

final class LabParserTests: XCTestCase {
    private func parse(_ text: String, _ country: LabCountry) -> ParsedResult? {
        LabParser.parse([ScannedLine(text: text)], country: country).first
    }

    func testGermanRows() {
        XCTAssertEqual(parse("Hämoglobin  14,8  g/dl  13,5 - 17,5", .germany),
                       ParsedResult(markerID: "hemoglobin", value: 14.8, unit: "g/dL", labRange: ValueRange(low: 13.5, high: 17.5)))
        XCTAssertEqual(parse("LDL-Cholesterin  138 +  mg/dl  < 130", .germany),
                       ParsedResult(markerID: "ldl", value: 138, unit: "mg/dL", labRange: ValueRange(low: nil, high: 130)))
        XCTAssertEqual(parse("Leukozyten  5,9  /nl  4,0 - 10,0", .germany)?.unit, "10⁹/L")
        XCTAssertEqual(parse("TSH basal  2,1  mU/l  0,4-4,0", .germany)?.markerID, "tsh")
        XCTAssertEqual(parse("GPT (ALAT)  28  U/l  < 50", .germany)?.markerID, "alt")
        XCTAssertEqual(parse("25-OH-Vitamin D  18,0  ng/ml  30 - 100", .germany)?.value, 18)
    }

    /// Every unit from a real German report, in its printed order.
    func testUnitsOfAGermanPracticeReport() {
        let rows: [(text: String, marker: String, value: Double, unit: String)] = [
            ("Leukozyten  6,1  1000/µl", "wbc", 6.1, "1000/µL"),
            ("Erythrozyten  4,9  Mill/µl", "rbc", 4.9, "Mill/µL"),
            ("Hämoglobin  14,8  g/dl", "hemoglobin", 14.8, "g/dL"),
            ("Hämatokrit  44,1  %", "hematocrit", 44.1, "%"),
            ("MCV  90  fl", "mcv", 90, "fL"),
            ("MCH  30,2  pg", "mch", 30.2, "pg"),
            ("MCHC  33,5  g/dl", "mchc", 33.5, "g/dL"),
            ("Thrombozyten  236  1000/µl", "platelets", 236, "1000/µL"),
            ("RDW  12,9  %", "rdw", 12.9, "%"),
            ("Kreatinin  0,92  mg/dl", "creatinine", 0.92, "mg/dL"),
            ("Gamma-GT  22  U/l", "ggt", 22, "U/L"),
            ("Triglyceride  110  mg/dl", "triglycerides", 110, "mg/dL")
        ]
        for row in rows {
            let result = parse(row.text, .germany)
            XCTAssertEqual(result?.markerID, row.marker, row.text)
            XCTAssertEqual(result?.value, row.value, row.text)
            XCTAssertEqual(result?.unit, row.unit, row.text)
            XCTAssertNil(result?.warning, row.text)
        }
    }

    /// The ranges of a real German report, which prints decimal points.
    func testRangesOfAGermanPracticeReport() {
        let rows: [(text: String, marker: String, low: Double?, high: Double?)] = [
            ("Leukozyten  6.1  1000/µl  3.9 - 10.2", "wbc", 3.9, 10.2),
            ("Erythrozyten  4.90  Mill/µl  4.30 - 5.75", "rbc", 4.3, 5.75),
            ("Hämoglobin  14.8  g/dl  13.5 - 17.2", "hemoglobin", 13.5, 17.2),
            ("Hämatokrit  44.1  %  39.5 - 50.5", "hematocrit", 39.5, 50.5),
            ("MCV  90  fl  80 - 99", "mcv", 80, 99),
            ("MCH  30.2  pg  27.0 - 33.5", "mch", 27, 33.5),
            ("MCHC  33.5  g/dl  31.5 - 36.0", "mchc", 31.5, 36),
            ("Thrombozyten  236  1000/µl  150 - 370", "platelets", 150, 370),
            ("RDW  12.9  %  9.0 - 17.0", "rdw", 9, 17),
            ("Glucose  92  mg/dl  < 100", "glucose", nil, 100),
            ("Bilirubin gesamt  0.60  mg/dl  0.20 - 1.20", "bilirubin", 0.2, 1.2),
            ("GOT  24  U/l  < 50", "ast", nil, 50),
            ("GPT  28  U/l  < 50", "alt", nil, 50),
            ("Gamma-GT  22  U/l  11 - 59", "ggt", 11, 59),
            ("Alkalische Phosphatase  70  U/l  40 - 150", "alp", 40, 150),
            ("Cholesterin  180  mg/dl  < 190", "cholesterol", nil, 190),
            ("HDL-Cholesterin  52  mg/dl  > 40", "hdl", 40, nil),
            ("Non-HDL-Cholesterin  128  mg/dl  < 145", "nonhdl", nil, 145),
            ("LDL-Cholesterin  110  mg/dl  < 115", "ldl", nil, 115),
            ("Triglyceride  110  mg/dl  < 150", "triglycerides", nil, 150),
            ("Kreatinin  0.92  mg/dl  0.72 - 1.25", "creatinine", 0.72, 1.25)
        ]
        for row in rows {
            let result = parse(row.text, .germany)
            XCTAssertEqual(result?.markerID, row.marker, row.text)
            XCTAssertEqual(result?.labRange, ValueRange(low: row.low, high: row.high), row.text)
            XCTAssertNil(result?.warning, row.text)
        }
    }

    /// Names as printed by a real German lab. The values are made up.
    func testNamesOfAGermanPracticeReport() {
        let rows: [(text: String, marker: String, value: Double)] = [
            ("MCV (Hk/Ery-Zahl)  90  fl  80 - 99", "mcv", 90),
            ("MCH (Hb/Ery-Zahl)  30.2  pg  27.0 - 33.5", "mch", 30.2),
            ("MCHC (Hb/Hk)  33.5  g/dl  31.5 - 36.0", "mchc", 33.5),
            ("RDW-CV: Ery-Volumenverteilungsbr.  12.9  %  9.0 - 17.0", "rdw", 12.9),
            ("Glucose (nüchtern) i. cNaF-Pl.(enz.)  92  mg/dl  < 100", "glucose", 92),
            ("Bilirubin (gesamt) i.S.  (Photom.)  0.60  mg/dl  0.20 - 1.20", "bilirubin", 0.6),
            ("Bilirubin (direkt) i.S.  (Photom.)  0.20  mg/dl  < 0.30", "bilirubin_direct", 0.2),
            ("ASAT (GOT) i.S.  (enz.)  24  U/l  < 50", "ast", 24),
            ("ALAT (GPT) i.S.  (enz.)  28  U/l  < 50", "alt", 28),
            ("GGT i.S.  (enz.)  22  U/l  11 - 59", "ggt", 22),
            ("Alkalische Phosphatase i.S.  (enz.)  70  U/l  40 - 150", "alp", 70),
            ("Cholesterin i.S.  (enz.)  180  mg/dl  < 190", "cholesterol", 180),
            ("HDL-Cholesterin i.S.  (enz.)  52  mg/dl  > 40", "hdl", 52),
            ("NON-HDL  128  mg/dl  < 145", "nonhdl", 128),
            ("LDL-Cholesterin i.S.  (Photom.)  110  mg/dl  < 115", "ldl", 110),
            ("Triglyceride i.S.  (enz.)  110  mg/dl  < 150", "triglycerides", 110),
            ("Kreatinin i.S.  (enz.)  0.92  mg/dl  0.72 - 1.25", "creatinine", 0.92),
            ("eGFR, auf Kreatinin bezogen  99  > 60", "egfr", 99),
            ("Harnsäure i.S.  (enz.)  5.1  mg/dl  3.5 - 7.2", "uric_acid", 5.1),
            ("Ferritin i.S.  (CMIA)  120  ng/ml  22 - 275", "ferritin", 120),
            ("Albumin i.S.  (Colorim.)  45  g/l  35 - 52", "albumin", 45),
            ("TSH basal i.S.  (CMIA)  1.80  mU/l  0.35 - 4.94", "tsh", 1.8)
        ]
        for row in rows {
            let result = parse(row.text, .germany)
            XCTAssertEqual(result?.markerID, row.marker, row.text)
            XCTAssertEqual(result?.value, row.value, row.text)
            XCTAssertNotNil(result?.labRange, row.text)
            XCTAssertNil(result?.warning, row.text)
        }
        XCTAssertEqual(parse("PT (INR)  1.0", .india)?.markerID, "inr")
        XCTAssertEqual(parse("T4 (frei)  1.2  ng/dl", .germany)?.markerID, "ft4")
    }

    func testInfectionTests() {
        // As printed on a real Indian report.
        let hcv = parse("HCV,IgG Test Value  0.0625  S/CO  < 0.90", .india)
        XCTAssertEqual(hcv, ParsedResult(markerID: "hcv_ab", value: 0.0625, unit: "S/CO", labRange: ValueRange(low: nil, high: 0.9)))
        XCTAssertEqual(parse("HCV,IgG Test Value  0.0625  S/CO  < 0.90", .germany), hcv)
        for heading in ["HCV IgG Antibody (Hepatitis C Virus)*, Serum", "Comment  Ref. Range"] {
            XCTAssertNil(parse(heading, .india), heading)
        }
        let rows: [(text: String, marker: String, value: Double, unit: String)] = [
            ("Anti-HCV  0,08  COI  < 0,9", "hcv_ab", 0.08, "COI"), ("Anti HCV  0.08  S/C0  < 1.0", "hcv_ab", 0.08, "S/CO"),
            ("HBsAg (Hepatitis B Surface Antigen)  0.21  S/CO  < 1.00", "hbsag", 0.21, "S/CO"),
            ("HBs-Antigen  0,4  Index  < 1,0", "hbsag", 0.4, "index"), ("Anti-HBs  153  IU/l  > 10", "hbs_ab", 153, "IU/L"),
            ("Anti-HBs quantitativ  153  mIU/ml  > 10", "hbs_ab", 153, "mIU/mL"),
            ("HIV 1 & 2 Antibodies, Serum  0.12  S/CO  < 1.00", "hiv_screen", 0.12, "S/CO"),
            ("HIV-1/2 Ag/Ab  0,12  COI  < 0,9", "hiv_screen", 0.12, "COI"),
            ("Röteln-IgG  45  IU/ml  > 10", "rubella_igg", 45, "IU/mL")
        ]
        for row in rows {
            let result = parse(row.text, row.text.contains("0,") ? .germany : .india)
            XCTAssertEqual(result?.markerID, row.marker, row.text)
            XCTAssertEqual(result?.value, row.value, row.text)
            XCTAssertEqual(result?.unit, row.unit, row.text)
            XCTAssertNil(result?.warning, row.text)
        }
        for name in ["HIV I & II Antibody", "HIV 1 & 2 Ag/Ab Test Value", "HIV-1/2 + p24", "HIV Ag/Ab Combo (HIV 1/2, p24)", "HIV 1 and 2 Antibodies, Serum"] {
            XCTAssertEqual(parse("\(name)  0.12  S/CO  < 1.00", .india)?.value, 0.12, name)
            XCTAssertEqual(parse("\(name)  0.12  S/CO  < 1.00", .india)?.markerID, "hiv_screen", name)
        }
        XCTAssertNil(parse("HIV-1 RNA PCR  20  copies/ml", .india))
        // Total antibodies still work, but those against one germ are never taken for them.
        XCTAssertEqual(parse("IgG  1050  mg/dl  700 - 1600", .germany)?.markerID, "igg")
        XCTAssertEqual(parse("Serum IgG  1050  mg/dl  700 - 1600", .india)?.markerID, "igg")
        XCTAssertNil(parse("Toxoplasma IgG  3.2  IU/ml  < 8", .india))
        XCTAssertNil(parse("CMV (IgG)  40  U/ml  < 6", .india))
    }

    /// The layout of a real Indian clotting report, with its notes. The values are made up.
    func testClottingReport() {
        let lines = [
            "Hematology", "Activated Partial Thromboplastin Time (APTT) Test, Sodium Citrate", "Photo-Optical-Clot Detection",
            "Date  05/Nov/2026  Unit  Bio Ref Interval", "01:49PM", "APTT  42.31  Sec  33.0 - 39.4", "Interpretation",
            "( Activated Partial Thromboplastin Time; PTT )",
            "APTT is the test which checks the “intrinsic coagulation” pathway and is useful for detecting screening of haemophilia A & B, screening of coagulation inhibitors like",
            "Raised APTT is found in - Liver disease, DIC, heparin treatment, circulating inhibitors (Lupus Anticoagulant), and haemophilia (deficiency of Factor VIII & IX).",
            "Prothrombin Time (PT INR), Sodium Citrate", "Date  05/Nov/2026  Unit  Bio Ref Interval", "01:49PM",
            "Prothrombin Time (PT)  13.52  Sec  12.0 - 14.4", "MNPT Value  13.2  Sec", "INR  1.04  0.8 - 1.3"
        ]
        for country in [LabCountry.india, .germany] {
            XCTAssertEqual(LabParser.parse(lines.map { ScannedLine(text: $0) }, country: country), [
                ParsedResult(markerID: "aptt", value: 42.31, unit: "s", labRange: ValueRange(low: 33, high: 39.4)),
                ParsedResult(markerID: "pt", value: 13.52, unit: "s", labRange: ValueRange(low: 12, high: 14.4)),
                ParsedResult(markerID: "inr", value: 1.04, unit: "ratio", labRange: ValueRange(low: 0.8, high: 1.3))
            ])
        }
    }

    func testLookalikeLettersAreRead() {
        // "APTT" and "HCT" in Cyrillic, and "MCH" in Greek and Cyrillic, as text recognition can return them.
        XCTAssertEqual(parse("\u{0410}\u{0420}\u{0422}\u{0422}  42.31  Sec  33.0 - 39.4", .india)?.markerID, "aptt")
        XCTAssertEqual(parse("\u{041D}\u{0421}\u{0422}  44.1  %  40 - 50", .india)?.markerID, "hematocrit")
        XCTAssertEqual(parse("\u{039C}\u{0421}\u{0397}  30.2  pg  27 - 33", .india)?.markerID, "mch")
        XCTAssertEqual(parse("Leukozyten  6,1  1000/\u{03BC}l  3,9 - 10,2", .germany)?.unit, "1000/µL")
        XCTAssertEqual(parse("\u{03B3}-GT  22  U/l  < 60", .germany)?.markerID, "ggt")
    }

    func testResultsInWords() {
        let rows: [(text: String, marker: String, finding: Finding)] = [
            ("HCV, IgG  Non Reactive", "hcv_ab", .nonReactive), ("HBsAg  Non-Reactive  Non Reactive", "hbsag", .nonReactive),
            ("Hepatitis B Surface Antigen (HBsAg), Serum  Negative", "hbsag", .nonReactive), ("HIV 1 & 2 Antibody  Non Reactive", "hiv_screen", .nonReactive),
            ("HIV I & II  NON REACTIVE", "hiv_screen", .nonReactive), ("HIV-Suchtest  negativ", "hiv_screen", .nonReactive),
            ("HBsAg  nicht nachweisbar", "hbsag", .nonReactive), ("Anti-HCV  nicht reaktiv", "hcv_ab", .nonReactive),
            // The first word is the result, the second the reference.
            ("HBsAg  Reactive  Non Reactive", "hbsag", .reactive), ("Anti-HBs  positiv", "hbs_ab", .reactive),
            ("Anti-HCV  grenzwertig  negativ", "hcv_ab", .borderline), ("Anti-HCV  Non Reactive  < 0.90", "hcv_ab", .nonReactive)
        ]
        for row in rows {
            let result = parse(row.text, .india)
            XCTAssertEqual(result?.markerID, row.marker, row.text)
            XCTAssertEqual(result?.finding, row.finding, row.text)
            XCTAssertEqual(result?.hasNumber, false, row.text)
            XCTAssertNotNil(result?.warning, row.text)
        }
        for note in ["A non reactive HIV result does not exclude recent infection within the last weeks", "HIV positive persons should see a specialist soon",
                     "Glucose  negative", "HBV DNA not detected",
                     "HIV infection can take up to 6 weeks to show in this test"] {
            XCTAssertNil(parse(note, .india), note)
        }

        // Two rows of the same test become one result.
        let lines = ["HCV IgG Antibody (Hepatitis C Virus)*, Serum", "HCV, IgG  Non Reactive", "HCV,IgG Test Value  0.0625  S/CO  < 0.90"]
        let both = LabParser.parse(lines.map { ScannedLine(text: $0) }, country: .india)
        XCTAssertEqual(both, [ParsedResult(markerID: "hcv_ab", value: 0.0625, unit: "S/CO", labRange: ValueRange(low: nil, high: 0.9), finding: .nonReactive)])
        let conflict = LabParser.parse(["HBsAg  Non Reactive", "HBsAg Test Value  5.2  S/CO  < 0.90"].map { ScannedLine(text: $0) }, country: .india)
        XCTAssertEqual(conflict.map(\.warning), ["The word and the number disagree"])
    }

    func testNotesBetweenRowsAreIgnored() {
        for note in ["Kleines Blutbild i. EDTA-Blut", "Risiko (siehe Diagnostikinfo 378):", "Sehr hohes Risiko/Sekundärprävention: < 55 mg/dl und",
                     "Reduktion um mindestens 50 %", "Hohes Risiko: < 70 mg/dl und Reduktion um mindestens 50 %", "Niedriges/moderates Risiko: < 100 mg/dl",
                     "ml/min per 1.73 qm; Abschätzung nach der CKD-EPI-Formel.", "Therapieziel bei symptomatischer Gicht <6 mg/dl",
                     "< 15 ng/ml entleerte Eisenspeicher", "> 150 ng/ml gefüllte Eisenspeicher, Entzündungsreaktion"] {
            XCTAssertNil(parse(note, .germany), note)
        }
    }

    func testOneSidedLimitsInOtherForms() {
        for limit in ["<100", "< 100", "‹ 100", "≤ 100", "<= 100", "bis 100", "(< 100)", "unter 100"] {
            XCTAssertEqual(parse("Glucose  92  mg/dl  \(limit)", .germany)?.labRange, ValueRange(low: nil, high: 100), limit)
        }
        for limit in [">40", "› 40", "≥ 40", "über 40"] {
            XCTAssertEqual(parse("HDL-Cholesterin  52  mg/dl  \(limit)", .germany)?.labRange, ValueRange(low: 40, high: nil), limit)
        }
        // The "<" was lost, so the app asks instead of guessing.
        XCTAssertNotNil(parse("GOT  24  U/l  50", .germany)?.warning)
        XCTAssertNil(parse("GOT  24  U/l  50", .germany)?.labRange)
    }

    func testRangeBeforeTheResult() {
        let blood = parse("Leukozyten  3.9 - 10.2  6.1  1000/µl", .germany)
        XCTAssertEqual(blood, ParsedResult(markerID: "wbc", value: 6.1, unit: "1000/µL", labRange: ValueRange(low: 3.9, high: 10.2)))
        let glucose = parse("Glucose  < 100  92  mg/dl", .germany)
        XCTAssertEqual(glucose?.value, 92)
        XCTAssertEqual(glucose?.labRange, ValueRange(low: nil, high: 100))
        // A minus sign after the result is a "low" flag here.
        let low = parse("Hämoglobin  12.1  -  13.5 - 17.2  g/dl", .germany)
        XCTAssertEqual(low?.value, 12.1)
        XCTAssertEqual(low?.labRange, ValueRange(low: 13.5, high: 17.2))
        // Here "<" belongs to the result.
        XCTAssertEqual(parse("CRP  < 0.6  mg/l  < 5", .germany)?.value, 0.6)
        XCTAssertEqual(parse("CRP  < 0.6  mg/l  0 - 5", .germany)?.value, 0.6)
    }

    func testRangeText() {
        let locale = Locale(identifier: "en_GB")
        XCTAssertEqual(ValueRange(low: nil, high: 100).text(locale: locale), "< 100")
        XCTAssertEqual(ValueRange(low: 40, high: nil).text(locale: locale), "> 40")
        XCTAssertEqual(ValueRange(low: 0.72, high: 1.25).text(locale: locale), "0.72 to 1.25")
    }

    func testUnitColumnCanBeAnywhere() {
        let expected = ParsedResult(markerID: "wbc", value: 6.1, unit: "1000/µL", labRange: ValueRange(low: 4, high: 10))
        XCTAssertEqual(parse("Leukozyten  6,1  1000/µl  4,0 - 10,0", .germany), expected)
        XCTAssertEqual(parse("Leukozyten  6,1  4,0 - 10,0  1000/µl", .germany), expected)
        XCTAssertEqual(parse("Leukozyten  1000/µl  6,1  4,0 - 10,0", .germany), expected)
        // Here 1000 really is the value.
        XCTAssertEqual(parse("Absolute Lymphocyte Count  1000/µl  1000 - 4000", .india)?.value, 1000)
    }

    func testManySpellingsOfUnits() {
        let cases: [(row: String, country: LabCountry, marker: String, unit: String)] = [
            ("Leukozyten 6,1 Tsd./µl", .germany, "wbc", "1000/µL"), ("Leukozyten 6,1 10^3/µl", .germany, "wbc", "1000/µL"),
            ("Leukozyten 6,1 x10E3/µl", .germany, "wbc", "1000/µL"), ("Leukozyten 6,1 10*3/µl", .germany, "wbc", "1000/µL"),
            ("Leukozyten 6,1 Gpt/l", .germany, "wbc", "10⁹/L"), ("WBC 6.1 10^9/L", .uk, "wbc", "10⁹/L"),
            ("WBC 6.1 x 10⁹ / L", .uk, "wbc", "10⁹/L"), ("Total Leucocyte Count 7500 cells/cu.mm", .india, "wbc", "/µL"),
            ("Erythrozyten 4,9 Mio./µl", .germany, "rbc", "Mill/µL"), ("Erythrozyten 4,9 Tpt/l", .germany, "rbc", "10¹²/L"),
            ("RBC Count 4.9 million/cmm", .india, "rbc", "Mill/µL"), ("RBC 4.9 10^12/L", .uk, "rbc", "10¹²/L"),
            ("Platelet Count 2.36 lacs/cu.mm", .india, "platelets", "lakh/µL"), ("Hemoglobin 14.8 gm/dl", .india, "hemoglobin", "g/dL"),
            ("Hemoglobin 14.8 g%", .india, "hemoglobin", "g/dL"), ("Hämatokrit 0,44 l/l", .germany, "hematocrit", "L/L"),
            ("Hämatokrit 44 Vol%", .germany, "hematocrit", "%"), ("MCH 1,8 fmol", .germany, "mch", "fmol"),
            ("Glucose 92 mg/100ml", .germany, "glucose", "mg/dL"), ("TSH 2.1 µIU/mL", .india, "tsh", "mIU/L"),
            ("TSH 2,1 µE/ml", .germany, "tsh", "mIU/L"), ("Insulin 8 mE/l", .germany, "insulin", "mIU/L"),
            ("GOT 24 E/l", .germany, "ast", "U/L"), ("SGPT 28 IU/L", .india, "alt", "U/L"),
            ("Ferritin 60 mcg/l", .uk, "ferritin", "µg/L"), ("Vitamin D 32 µg/l", .germany, "vitamin_d", "ng/mL"),
            ("Kreatinin 81 umol/l", .germany, "creatinine", "µmol/L"), ("Serum Creatinine 81 micromol/L", .uk, "creatinine", "µmol/L"),
            ("GFR (CKD-EPI 2021) 99 ml/min/1,73m²", .germany, "egfr", "mL/min"), ("HbA1c 36 mmol/mol Hb", .germany, "hba1c", "mmol/mol"),
            ("D-Dimer 0,3 mg/l FEU", .germany, "ddimer", "mg/L"), ("WBC 7500 cells / cu mm", .india, "wbc", "/µL"),
            ("BSG 8 mm / h", .germany, "esr", "mm/h"), ("GOT 60 H U / l", .germany, "ast", "U/L"),
            ("BSG 8 mm/1h", .germany, "esr", "mm/h"), ("ESR 8 mm/1st hr", .india, "esr", "mm/h"), ("PTT 30 sek.", .germany, "aptt", "s")
        ]
        for test in cases {
            let result = parse(test.row, test.country)
            XCTAssertEqual(result?.markerID, test.marker, test.row)
            XCTAssertEqual(result?.unit, test.unit, test.row)
            XCTAssertNil(result?.warning, test.row)
        }
    }

    func testOtherMetricUnitsAreConvertedAndFlagged() throws {
        let result = try XCTUnwrap(parse("LDL-Cholesterin 1,2 g/l < 1,3", .germany))
        XCTAssertEqual(result.unit, "mg/dL")
        XCTAssertEqual(result.value, 120, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(result.labRange?.high), 130, accuracy: 0.001)
        XCTAssertNotNil(result.warning)
    }

    func testUnitInTheNameOrAfterTheRange() {
        XCTAssertEqual(parse("Leukozyten (1000/µl) 6,1", .germany), ParsedResult(markerID: "wbc", value: 6.1, unit: "1000/µL"))
        // The upper limit must not be read as part of "1000/µl".
        XCTAssertEqual(parse("Total Leucocyte Count 7500 4000 - 11000 /µl", .india),
                       ParsedResult(markerID: "wbc", value: 7500, unit: "/µL", labRange: ValueRange(low: 4000, high: 11000)))
    }

    func testLookalikeNames() {
        XCTAssertEqual(parse("CA 15-3 22 U/ml", .germany)?.markerID, "ca153")
        XCTAssertEqual(parse("CA 15-3 22 U/ml", .germany)?.value, 22)
        XCTAssertEqual(parse("Nicht-HDL-Cholesterin 140 mg/dl", .germany)?.markerID, "nonhdl")
        XCTAssertEqual(parse("CK-MB 12 U/l", .germany)?.markerID, "ck_mb")
        XCTAssertEqual(parse("Bilirubin indirekt 0,4 mg/dl", .germany)?.markerID, "bilirubin_indirect")
        XCTAssertEqual(parse("Blood Urea Nitrogen 14 mg/dl", .india)?.markerID, "bun")
        XCTAssertEqual(parse("Glomeruläre Filtrationsrate 95 ml/min", .germany)?.markerID, "egfr")
        XCTAssertEqual(parse("INR 1,0", .germany), ParsedResult(markerID: "inr", value: 1, unit: "ratio"))
        XCTAssertEqual(parse("BUN/Creatinine Ratio 15", .india)?.markerID, "bun_creatinine")
        XCTAssertNil(parse("Leukozyten im Urin 5 /µl", .germany))
    }

    func testMisreadUnitsAreRepaired() {
        XCTAssertEqual(parse("Thrombozyten  236  1000/yl", .germany)?.unit, "1000/µL")
        XCTAssertEqual(parse("Erythrozyten  4,9  Mill/pl", .germany)?.unit, "Mill/µL")
        XCTAssertEqual(parse("Kreatinin  0,92  mg/d1", .germany)?.unit, "mg/dL")
        XCTAssertEqual(parse("GOT  U/1  24", .germany)?.value, 24)
        XCTAssertNil(parse("MCV  90  f1", .germany)?.warning)
    }

    func testBritishAndIndianRows() {
        XCTAssertEqual(parse("Haemoglobin  148  g/L  130 - 170", .uk)?.unit, "g/L")
        XCTAssertEqual(parse("Vitamin B12  350  pg/mL  200-900", .india)?.value, 350)
        XCTAssertEqual(parse("Total Leucocyte Count  7,500  /cumm  4,000 - 11,000", .india),
                       ParsedResult(markerID: "wbc", value: 7500, unit: "/µL", labRange: ValueRange(low: 4000, high: 11000)))
        XCTAssertEqual(parse("Platelet Count  2.5  lakhs/cumm  1.5 - 4.5", .india)?.unit, "lakh/µL")
    }

    func testUnitPicksTheRightMarker() {
        XCTAssertEqual(parse("Neutrophile  58  %  40 - 75", .germany)?.markerID, "neutrophils_pct")
        XCTAssertEqual(parse("Neutrophile  3,4  G/l  1,8 - 7,5", .germany)?.markerID, "neutrophils")
        XCTAssertEqual(parse("Lipoprotein (a)  12  mg/dl  < 30", .germany)?.markerID, "lpa_mass")
    }

    func testUnsureRowsAreFlagged() {
        XCTAssertNotNil(parse("Ferritin  22", .germany)?.warning)
        XCTAssertNotNil(parse("CRP  < 0,6  mg/l  < 5", .germany)?.warning)
        XCTAssertNotNil(LabParser.parse([ScannedLine(text: "Ferritin 22 µg/l", confidence: 0.3)], country: .germany).first?.warning)
        XCTAssertNil(parse("Ferritin  22  µg/l  30 - 400", .germany)?.warning)
    }

    func testOtherTextIsIgnored() {
        XCTAssertNil(parse("Patient: Mustermann, geb. 01.01.1980", .germany))
        XCTAssertEqual(parse("LDL/HDL-Quotient  2,4", .germany)?.markerID, "ldl_hdl")
        XCTAssertNil(parse("Albumin/Creatinin-Quotient  12  mg/g  < 30", .germany))
    }

    func testColumnsBecomeRows() {
        let pieces = [
            ReportScanner.Piece(text: "14,8", confidence: 1, box: CGRect(x: 0.4, y: 0.801, width: 0.1, height: 0.02)),
            ReportScanner.Piece(text: "Ferritin", confidence: 1, box: CGRect(x: 0.1, y: 0.76, width: 0.2, height: 0.02)),
            ReportScanner.Piece(text: "Hämoglobin", confidence: 0.9, box: CGRect(x: 0.1, y: 0.8, width: 0.2, height: 0.02))
        ]
        XCTAssertEqual(ReportScanner.rows(from: pieces).map(\.text), ["Hämoglobin  14,8", "Ferritin"])
    }
}

final class AssessmentTests: XCTestCase {
    private let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 11, day: 4))!
    private func profile(_ sex: Sex = .male, born: Int = 1988) -> Profile {
        Profile(name: "Alex", sex: sex, birthDate: Calendar(identifier: .gregorian).date(from: DateComponents(year: born, month: 5, day: 1))!)
    }

    private func point(_ id: String, _ value: Double, _ range: ValueRange? = nil, daysAgo: Double = 0, sex: Sex = .male, born: Int = 1988) throws -> HistoryPoint {
        let marker = try XCTUnwrap(Catalog.byID[id], id)
        let person = profile(sex, born: born)
        let day = date.addingTimeInterval(-daysAgo * 86400)
        let result = LabResult(markerID: id, value: value, unit: marker.baseUnit.symbol, labRange: range)
        var test = BloodTest(profileID: person.id, date: day, country: .germany, results: [result])
        test.fasting = true
        return HistoryPoint(test: test, result: result, marker: marker,
                            evaluation: .of(result, marker: marker, profile: person, date: day))
    }

    private func overview(_ values: [(String, Double)]) throws -> Overview {
        let points = try values.map { try point($0.0, $0.1) }
        return try XCTUnwrap(Overview.of(points, profile: profile()))
    }

    private let animalFoods = #"\b(meat|beef|fish|salmon|mackerel|herring|sardines|anchovies|seafood|shellfish|poultry|offal|sausages?)\b"#
    private let eggs = #"\beggs?\b"#
    private let dairy = #"\b(dairy|milk|butter|ghee|cream|cheese|curd|paneer)\b"#

    /// Every step the app can show to one person, with its key.
    private func allSteps(_ audience: Audience) -> [(String, String)] {
        var found: [(String, String)] = []
        for (key, entry) in Advice.entries {
            for step in entry.advice(for: audience).steps { found.append((key, step)) }
        }
        for guide in DietGuide.all(for: audience) {
            for step in guide.steps { found.append((guide.id, step)) }
        }
        return found
    }

    private func mentions(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    func testOnlyKnownTagsAreUsed() throws {
        for file in ["advice", "diet", "markers"] {
            let url = try XCTUnwrap(Bundle.main.url(forResource: file, withExtension: "txt"))
            for line in Catalog.dataLines(try String(contentsOf: url, encoding: .utf8)) {
                XCTAssertEqual(line.filter { $0 == "[" }.count, line.filter { $0 == "]" }.count, line)
                for part in line.components(separatedBy: "[").dropFirst() {
                    let segment = part.components(separatedBy: "]")[0]
                    let tags = segment.components(separatedBy: ":")[0].components(separatedBy: ",")
                    XCTAssertTrue(segment.contains(":") && Set(tags).isSubset(of: Audience.allTags), segment)
                }
            }
        }
    }

    func testEveryTextFitsEveryPerson() {
        for sex in Sex.allCases {
            for diet in Diet.allCases {
                let audience = Audience(sex: sex, diet: diet)
                for (key, entry) in Advice.entries {
                    let advice = entry.advice(for: audience)
                    XCTAssertFalse(advice.meaning.isEmpty, "\(key) \(sex) \(diet)")
                    XCTAssertFalse(advice.steps.isEmpty, "\(key) \(sex) \(diet)")
                    for text in [advice.meaning] + advice.steps {
                        for flaw in ["[", "]", "  ", " ,", " .", "..", ",.", ": ,"] { XCTAssertFalse(text.contains(flaw), "\(key) \(sex) \(diet): \(text)") }
                    }
                }
                for marker in Catalog.markers { XCTAssertFalse(audience.text(marker.info).isEmpty, marker.id) }
            }
        }
    }

    func testFoodFitsTheDiet() {
        for sex in Sex.allCases {
            for (key, step) in allSteps(Audience(sex: sex, diet: .vegan)) {
                // Plant milk, vegan cheese and "Nori has less" are fine. So is a hint about what is not vegan.
                let bare = step.replacingOccurrences(of: #"[Pp]lant milk|vegan cheese|milk from the breast"#, with: "", options: .regularExpression)
                XCTAssertFalse(mentions(animalFoods, bare) || mentions(eggs, bare) || mentions(dairy, bare), "\(key): \(step)")
            }
            for (key, step) in allSteps(Audience(sex: sex, diet: .indianVegetarian)) {
                XCTAssertFalse(mentions(animalFoods, step) || mentions(eggs, step), "\(key): \(step)")
            }
            for (key, step) in allSteps(Audience(sex: sex, diet: .vegetarian)) { XCTAssertFalse(mentions(animalFoods, step), "\(key): \(step)") }
            for (key, step) in allSteps(Audience(sex: sex, diet: .pescetarian)) {
                XCTAssertFalse(mentions(#"\b(meat|beef|poultry|offal|sausages?)\b"#, step), "\(key): \(step)")
            }
        }
        XCTAssertTrue(allSteps(Audience(sex: .male, diet: .none)).contains { $0.1.contains("red meat") })
        XCTAssertTrue(DietGuide.all(for: Audience(sex: .male, diet: .none)).isEmpty)
    }

    func testTextsFitTheSex() {
        let female = #"\b(pregnan\w*|periods?|menopause|menstrual|gynecologist|breast\w*|the pill|your cycle|women)\b"#
        let male = #"\b(prostate|ejaculation|testes|testicle|erection)\b"#
        for diet in Diet.allCases {
            let man = Audience(sex: .male, diet: diet)
            let woman = Audience(sex: .female, diet: diet)
            for (key, entry) in Advice.entries {
                let forMan = entry.advice(for: man)
                XCTAssertFalse(mentions(female, ([forMan.meaning] + forMan.steps).joined(separator: " ").replacingOccurrences(of: "Spend short periods", with: "")), key)
                let forWoman = entry.advice(for: woman)
                if key != "psa high" { XCTAssertFalse(mentions(male, ([forWoman.meaning] + forWoman.steps).joined(separator: " ")), key) }
            }
            for marker in Catalog.markers {
                XCTAssertFalse(mentions(female, man.text(marker.info)), marker.id)
                XCTAssertFalse(mentions(male, woman.text(marker.info)), marker.id)
            }
        }
        XCTAssertFalse(Assessment.disclaimer(for: profile(.male).audience).contains("pregnant"))
        XCTAssertTrue(Assessment.disclaimer(for: profile(.female).audience).contains("pregnant"))
    }

    func testDietNotes() throws {
        // Vegan is the starting point until something else is chosen.
        let normal = Assessment.of(try point("b12", 400), previous: nil, profile: profile())
        XCTAssertTrue(try XCTUnwrap(normal.dietNote).contains("supplement"))
        XCTAssertFalse(normal.dietSteps.isEmpty)
        XCTAssertNil(Assessment.of(try point("b12", 2000), previous: nil, profile: profile()).dietNote)
        var eatsAll = profile()
        eatsAll.diet = Diet.none
        XCTAssertNil(Assessment.of(try point("b12", 400), previous: nil, profile: eatsAll).dietNote)

        let all = try overview([("ferritin", 12), ("b12", 400), ("zinc", 200)])
        XCTAssertEqual(all.diet.first?.id, "iron")
        XCTAssertEqual(all.diet.first?.state, .low)
        XCTAssertEqual(all.diet.first { $0.id == "b12" }?.state, .fine)
        XCTAssertEqual(all.diet.first { $0.id == "vitamin_d" }?.state, .untested)
        XCTAssertNil(all.diet.first { $0.id == "zinc" })
    }

    func testEveryAdviceLineIsValid() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "advice", withExtension: "txt"))
        var seen = Set<String>()
        for line in Catalog.dataLines(try String(contentsOf: url, encoding: .utf8)) {
            let entries = try XCTUnwrap(Advice.parseLine(line), line)
            for entry in entries {
                XCTAssertTrue(seen.insert(entry.key).inserted, "Twice: \(entry.key)")
                XCTAssertNotNil(Catalog.byID[entry.key.components(separatedBy: " ")[0]], entry.key)
            }
        }
        XCTAssertGreaterThan(seen.count, 200)
    }

    func testOneMarker() throws {
        let low = Assessment.of(try point("ferritin", 12), previous: try point("ferritin", 60, daysAgo: 200), profile: profile())
        XCTAssertEqual(low.title, "Low")
        XCTAssertTrue(low.text.contains("this is a change"))
        XCTAssertTrue(low.steps.contains { $0.contains("lentils") })
        XCTAssertNil(low.warning)

        let normal = Assessment.of(try point("ferritin", 100), previous: nil, profile: profile())
        XCTAssertEqual(normal.title, "In range")
        XCTAssertTrue(normal.steps.isEmpty)

        XCTAssertNotNil(Assessment.of(try point("potassium", 6.2), previous: nil, profile: profile()).warning)
        XCTAssertNil(Assessment.of(try point("potassium", 5.3), previous: nil, profile: profile()).warning)
        // Without a text of its own, a result still gets a neutral note.
        XCTAssertFalse(Assessment.of(try point("mpv", 6), previous: nil, profile: profile()).text.isEmpty)
    }

    func testSugarIsRatedEvenIfTheLabCallsItNormal() throws {
        let result = Assessment.of(try point("hba1c", 5.9, ValueRange(low: 4, high: 6)), previous: nil, profile: profile())
        XCTAssertTrue(result.text.contains("Your lab counts this as normal"))
        XCTAssertTrue(result.text.contains("prediabetes"))
        XCTAssertFalse(result.steps.isEmpty)
    }

    func testNoAdviceForChildren() throws {
        let child = try point("ferritin", 5, ValueRange(low: 15, high: 100), born: 2016)
        XCTAssertTrue(Assessment.of(child, previous: nil, profile: profile(born: 2016)).steps.isEmpty)
        XCTAssertTrue(try XCTUnwrap(Overview.of([child], profile: profile(born: 2016))).patterns.isEmpty)
    }

    func testResultsThatFitTogether() throws {
        XCTAssertEqual(try overview([("ferritin", 9), ("hemoglobin", 11), ("mcv", 74)]).patterns.map(\.id), ["pattern-iron"])
        XCTAssertEqual(try overview([("tsh", 7), ("ft4", 1.2)]).patterns.first?.title, "TSH is high, but free T4 is normal")
        XCTAssertEqual(try overview([("tsh", 0.05), ("ft4", 2.5)]).patterns.first?.title, "Signs of an overactive thyroid")
        XCTAssertEqual(try overview([("ldl", 160), ("nonhdl", 190)]).patterns.map(\.id), ["pattern-cholesterol"])
        XCTAssertEqual(try overview([("triglycerides", 210), ("hdl", 34), ("glucose", 108)]).patterns.map(\.id), ["pattern-metabolic"])
        XCTAssertEqual(try overview([("ast", 90), ("ck", 1500), ("alt", 60), ("ggt", 20)]).patterns.map(\.id), ["pattern-muscle"])
        XCTAssertEqual(try overview([("alt", 90), ("ggt", 120)]).patterns.map(\.id), ["pattern-liver"])
        XCTAssertEqual(try overview([("bilirubin", 1.8), ("alt", 20), ("alp", 70), ("hemoglobin", 15)]).patterns.map(\.id), ["pattern-gilbert"])
        XCTAssertEqual(try overview([("aptt", 41), ("pt", 16), ("inr", 1.1)]).patterns.map(\.id), ["pattern-clotting"])
        XCTAssertEqual(try overview([("creatinine", 1.3), ("egfr", 75)]).patterns.map(\.id), ["pattern-kidneys"])
    }

    func testOverviewSortsResults() throws {
        let all = try overview([("ferritin", 100), ("tsh", 2), ("uric_acid", 8), ("potassium", 6.3)])
        XCTAssertEqual(all.title, "Please contact a doctor")
        XCTAssertEqual(all.urgent.map(\.id), ["potassium"])
        XCTAssertEqual(all.others.map(\.id), ["uric_acid"])
        XCTAssertEqual(all.goodSystems, [.blood, .thyroid])
        XCTAssertEqual(try overview([("ferritin", 100), ("tsh", 2)]).title, "Everything is in range")
    }

    func testOldResultsAreNotCombined() throws {
        let apart = try XCTUnwrap(Overview.of([try point("alt", 90), try point("ggt", 120, daysAgo: 200)], profile: profile()))
        XCTAssertTrue(apart.patterns.isEmpty)
        XCTAssertEqual(apart.others.count, 2)
        let old = try XCTUnwrap(Overview.of([try point("alt", 90), try point("ggt", 120, daysAgo: 800)], profile: profile()))
        XCTAssertEqual(old.others.map(\.id), ["alt"])
        XCTAssertTrue(old.note.contains("left out"))
    }
}

/// Draws reports with made-up values and reads them with the real text recognition.
final class ScannerTests: XCTestCase {
    private typealias Cell = (x: CGFloat, text: String)

    private func image(_ rows: [(y: CGFloat, size: CGFloat, cells: [Cell])], font name: String, barcode: Bool = false) throws -> CGImage {
        let size = CGSize(width: 1240, height: 900)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for row in rows {
                for cell in row.cells {
                    let font = UIFont(name: name, size: row.size) ?? .systemFont(ofSize: row.size)
                    (cell.text as NSString).draw(at: CGPoint(x: cell.x, y: row.y), withAttributes: [.font: font, .foregroundColor: UIColor.black])
                }
            }
            if barcode {
                UIColor.black.setFill()
                for index in 0..<50 { context.fill(CGRect(x: 930 + index * 4, y: 12, width: index % 3 == 0 ? 3 : 1, height: 26)) }
            }
        }
        return try XCTUnwrap(picture.cgImage)
    }

    private func read(_ image: CGImage, _ country: LabCountry) async throws -> [String: ParsedResult] {
        let lines: [ScannedLine]
        do { lines = try await ReportScanner.lines(in: [image]) } catch { throw XCTSkip("Text recognition is not available here: \(error)") }
        print("SCANNED", lines.map(\.text))
        if lines.isEmpty { throw XCTSkip("Text recognition returned nothing here") }
        return Dictionary(uniqueKeysWithValues: LabParser.parse(lines, country: country).map { ($0.markerID, $0) })
    }

    private func check(_ found: [String: ParsedResult], _ expected: [(id: String, value: Double, unit: String, low: Double?, high: Double?)]) {
        XCTAssertEqual(Set(found.keys), Set(expected.map(\.id)))
        for item in expected {
            XCTAssertEqual(found[item.id]?.value, item.value, item.id)
            XCTAssertEqual(found[item.id]?.unit, item.unit, item.id)
            XCTAssertEqual(found[item.id]?.labRange, ValueRange(low: item.low, high: item.high), item.id)
        }
    }

    func testIndianClottingAndInfectionReport() async throws {
        let picture = try image([
            (16, 17, [(530, "Hematology")]), (44, 18, [(60, "Activated Partial Thromboplastin Time (APTT) Test, Sodium Citrate")]),
            (92, 20, [(60, "Date"), (310, "05/Nov/2026"), (940, "Unit"), (1020, "Bio Ref Interval")]), (120, 20, [(310, "01:49PM")]),
            (150, 17, [(76, "APTT"), (310, "42.31"), (940, "Sec"), (1020, "33.0 - 39.4")]),
            (210, 16, [(60, "Raised APTT is found in - Liver disease, DIC, heparin treatment, and haemophilia (deficiency of Factor VIII & IX).")]),
            (300, 18, [(60, "Prothrombin Time (PT INR), Sodium Citrate")]),
            (350, 20, [(60, "Date"), (310, "05/Nov/2026"), (940, "Unit"), (1020, "Bio Ref Interval")]), (378, 20, [(310, "01:49PM")]),
            (408, 17, [(76, "Prothrombin Time (PT)"), (310, "13.52"), (940, "Sec"), (1020, "12.0 - 14.4")]),
            (436, 17, [(76, "MNPT Value"), (310, "13.2"), (940, "Sec")]), (464, 17, [(76, "INR"), (310, "1.04"), (1020, "0.8 - 1.3")]),
            (540, 18, [(60, "HCV IgG Antibody (Hepatitis C Virus)*, Serum")]), (572, 17, [(76, "HCV, IgG"), (610, "Non Reactive")]),
            (600, 17, [(76, "HCV,IgG Test Value"), (610, "0.0713"), (930, "S/CO"), (1090, "< 0.90")])
        ], font: "Helvetica", barcode: true)
        let found = try await read(picture, .india)
        check(found, [("aptt", 42.31, "s", 33, 39.4), ("pt", 13.52, "s", 12, 14.4), ("inr", 1.04, "ratio", 0.8, 1.3), ("hcv_ab", 0.0713, "S/CO", nil, 0.9)])
        XCTAssertEqual(found["hcv_ab"]?.finding, .nonReactive)
    }

    func testGermanPracticeReport() async throws {
        let rows: [(String, String, String, String)] = [
            ("Leukozyten", "6.1", "1000/µl", "3.9 - 10.2"), ("Erythrozyten", "4.90", "Mill/µl", "4.30 - 5.75"), ("Hämoglobin", "14.8", "g/dl", "13.5 - 17.2"),
            ("MCV (Hk/Ery-Zahl)", "90", "fl", "80 - 99"), ("Glucose (nüchtern) i. cNaF-Pl.(enz.)", "92", "mg/dl", "< 100"),
            ("ASAT (GOT) i.S.            (enz.)", "24", "U/l", "< 50"), ("HDL-Cholesterin i.S.       (enz.)", "52", "mg/dl", "> 40"),
            ("Kreatinin i.S.             (enz.)", "0.92", "mg/dl", "0.72 - 1.25")
        ]
        let picture = try image(rows.enumerated().map { index, row in
            (CGFloat(60 + index * 38), 22, [(60, row.0), (640, row.1), (780, row.2), (960, row.3)])
        }, font: "Courier")
        check(try await read(picture, .germany), [
            ("wbc", 6.1, "1000/µL", 3.9, 10.2), ("rbc", 4.9, "Mill/µL", 4.3, 5.75), ("hemoglobin", 14.8, "g/dL", 13.5, 17.2), ("mcv", 90, "fL", 80, 99),
            ("glucose", 92, "mg/dL", nil, 100), ("ast", 24, "U/L", nil, 50), ("hdl", 52, "mg/dL", 40, nil), ("creatinine", 0.92, "mg/dL", 0.72, 1.25)
        ])
    }
}

final class CompatibilityTests: XCTestCase {
    func testDataFromOlderVersionsStillOpens() throws {
        let person = Profile(name: "Alex", sex: .female, birthDate: Date(timeIntervalSince1970: 0))
        let test = BloodTest(profileID: person.id, date: Date(timeIntervalSince1970: 0), country: .germany)
        // Without a value the new fields are not written at all, just like in older versions.
        let personJSON = try JSONEncoder().encode(person)
        let testJSON = try JSONEncoder().encode(test)
        XCTAssertFalse(String(decoding: personJSON, as: UTF8.self).contains("diet"))
        XCTAssertFalse(String(decoding: testJSON, as: UTF8.self).contains("place"))
        XCTAssertEqual(try JSONDecoder().decode(Profile.self, from: personJSON).eating, .vegan)
        XCTAssertEqual(try JSONDecoder().decode(BloodTest.self, from: testJSON).location, "Germany")
    }

    func testPlaceAndDietAreSaved() throws {
        var person = Profile(name: "Alex", sex: .female, birthDate: Date(timeIntervalSince1970: 0))
        person.diet = .indianVegetarian
        var test = BloodTest(profileID: person.id, date: Date(timeIntervalSince1970: 0), country: .india)
        test.place = "City Lab"
        XCTAssertEqual(try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(person)), person)
        let saved = try JSONDecoder().decode(BloodTest.self, from: JSONEncoder().encode(test))
        XCTAssertEqual(saved.location, "City Lab, India")
        test.country = .other
        XCTAssertEqual(test.location, "City Lab")
    }
}

final class IntakeTests: XCTestCase {
    func testEveryLineIsValid() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "intakes", withExtension: "txt"))
        for line in Catalog.dataLines(try String(contentsOf: url, encoding: .utf8)) {
            let substance = try XCTUnwrap(Substance.parseLine(line), line)
            XCTAssertFalse(substance.markerIDs.isEmpty, line)
            for id in substance.markerIDs { XCTAssertNotNil(Catalog.byID[id], "\(substance.id): \(id)") }
            for sex in Sex.allCases {
                for diet in Diet.allCases { XCTAssertFalse(Audience(sex: sex, diet: diet).text(substance.effect).isEmpty, substance.id) }
            }
        }
    }

    func testNamesAreRecognised() {
        XCTAssertEqual(Substance.matching("Vitamin B12 1000 µg")?.id, "b12")
        XCTAssertEqual(Substance.matching("Pantoprazol 20 mg")?.id, "acid_blocker")
        XCTAssertEqual(Substance.matching("L-Thyroxin 75")?.id, "thyroxine")
        XCTAssertEqual(Substance.matching("Folsäure")?.id, "folic_acid")
        // The salt a medicine is made with is not a supplement.
        XCTAssertEqual(Substance.allMatching("Losartan-Kalium 50 mg").map(\.id), ["ace"])
        XCTAssertEqual(Substance.allMatching("Atorvastatin-Calcium").map(\.id), ["statin"])
        XCTAssertEqual(Substance.allMatching("Kalium").map(\.id), ["potassium"])
        XCTAssertEqual(Substance.matching("Levothyroxin 75")?.id, "thyroxine")
        XCTAssertEqual(Substance.matching("Ferro sanol")?.id, "iron")
        XCTAssertEqual(Substance.matching("ASS 100")?.id, "antiplatelet")
        XCTAssertEqual(Substance.matching("Vitamin D3 + K2")?.id, "vitamin_d")
        XCTAssertNil(Substance.matching("Ashwagandha"))
    }

    func testActiveDays() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        var intake = Intake(profileID: UUID(), name: "Iron", start: start)
        XCTAssertFalse(intake.isActive(on: start.addingTimeInterval(-3 * 86_400)))
        XCTAssertTrue(intake.isActive(on: start.addingTimeInterval(900 * 86_400)))
        intake.end = start.addingTimeInterval(10 * 86_400)
        XCTAssertTrue(intake.isActive(on: start.addingTimeInterval(10 * 86_400)))
        XCTAssertFalse(intake.isActive(on: start.addingTimeInterval(12 * 86_400)))
    }
}

final class SharingTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_780_000_000)

    private func sender() -> (AppData, Profile) {
        var data = AppData()
        var person = Profile(name: "Alex", sex: .male, birthDate: Date(timeIntervalSince1970: 0))
        person.diet = .vegan
        let other = Profile(name: "Sam", sex: .female, birthDate: Date(timeIntervalSince1970: 0))
        data.profiles = [person, other]
        data.tests = [test(person, [("ferritin", 12), ("tsh", 2)]), test(other, [("ferritin", 40)])]
        data.intakes = [Intake(profileID: person.id, name: "Iron", start: date), Intake(profileID: other.id, name: "Zinc", start: date)]
        return (data, person)
    }

    private func test(_ person: Profile, _ values: [(String, Double)], daysLater: Double = 0) -> BloodTest {
        BloodTest(profileID: person.id, date: date.addingTimeInterval(daysLater * 86_400), country: .germany,
                  results: values.map { LabResult(markerID: $0.0, value: $0.1, unit: Catalog.byID[$0.0]!.baseUnit.symbol) })
    }

    func testFileHoldsOnlyOnePersonAndNeedsTheCode() throws {
        let (data, person) = sender()
        let file = PersonFile(profile: person, data: data)
        XCTAssertEqual(file.tests.count, 1)
        XCTAssertEqual(file.intakes.map(\.name), ["Iron"])
        let code = PersonFile.newCode()
        XCTAssertEqual(code.count, 14)
        XCTAssertNotEqual(code, PersonFile.newCode())
        let encrypted = try file.encrypted(code: code, iterations: 1000)
        XCTAssertNil(encrypted.range(of: Data("Alex".utf8)))
        XCTAssertEqual(try PersonFile.open(encrypted, code: code.lowercased().replacingOccurrences(of: "-", with: " ")), file)
        XCTAssertThrowsError(try PersonFile.open(encrypted, code: "AAAA-AAAA-AAAA"))
        // A shared person is not a backup, and the other way round.
        XCTAssertThrowsError(try Backup.decrypt(encrypted, password: PersonFile.clean(code)))
        XCTAssertThrowsError(try PersonFile.open(Backup.encrypt(data, password: "ABCDEFGH", iterations: 1000), code: "ABCDEFGH"))
    }

    func testSendingTwiceAddsNothingTwice() {
        var (data, person) = sender()
        var phone = AppData()
        phone.profiles = [Profile(name: "Robin", sex: .female, birthDate: date)]
        XCTAssertEqual(PersonFile(profile: person, data: data).merge(into: &phone, as: nil), PersonFile.Counts(added: 1))
        XCTAssertEqual(PersonFile(profile: person, data: data).merge(into: &phone, as: nil), PersonFile.Counts(unchanged: 1))
        XCTAssertEqual(phone.profiles.count, 2)
        XCTAssertEqual(phone.intakes?.count, 1)

        // A new test and a corrected value.
        data.tests[0].results[0].value = 15
        data.tests[0].modified = date
        data.tests.append(test(person, [("ferritin", 30)], daysLater: 90))
        person = data.profiles[0]
        XCTAssertEqual(PersonFile(profile: person, data: data).merge(into: &phone, as: nil), PersonFile.Counts(added: 1, updated: 1))
        XCTAssertEqual(phone.tests.count, 2)
        XCTAssertEqual(phone.tests[0].results[0].value, 15)
    }

    func testNewerVersionOnThisPhoneStays() {
        var (data, person) = sender()
        var phone = AppData()
        data.tests[0].modified = date
        PersonFile(profile: person, data: data).merge(into: &phone, as: nil)
        phone.tests[0].note = "Checked"
        phone.tests[0].modified = date.addingTimeInterval(60)
        XCTAssertEqual(PersonFile(profile: person, data: data).merge(into: &phone, as: nil), PersonFile.Counts(unchanged: 1))
        XCTAssertEqual(phone.tests[0].note, "Checked")
        person.name = "Alexander"
        XCTAssertEqual(phone.profiles[0].name, "Alex")
    }

    func testAnOlderFileNeverUndoesNewerDetails() {
        var (data, person) = sender()
        person.heightCm = 170
        person.detailsChanged = date
        var local = person
        local.heightCm = 180
        local.detailsChanged = date.addingTimeInterval(60)
        var phone = AppData()
        phone.profiles = [local]
        PersonFile(profile: person, data: data).merge(into: &phone, as: local.id)
        XCTAssertEqual(phone.profiles[0].heightCm, 180)
        person.detailsChanged = date.addingTimeInterval(120)
        PersonFile(profile: person, data: data).merge(into: &phone, as: local.id)
        XCTAssertEqual(phone.profiles[0].heightCm, 170)
    }

    func testMergesIntoAPersonEnteredByHand() {
        let (data, person) = sender()
        var phone = AppData()
        let local = Profile(name: "My partner", sex: .male, birthDate: date)
        phone.profiles = [local]
        // The same report, typed in here with one value less.
        phone.tests = [test(local, [("ferritin", 12)])]
        let file = PersonFile(profile: person, data: data)
        XCTAssertNil(file.match(in: phone))
        XCTAssertEqual(file.merge(into: &phone, as: local.id), PersonFile.Counts(updated: 1))
        XCTAssertEqual(phone.profiles.map(\.name), ["My partner"])
        XCTAssertEqual(phone.tests.count, 1)
        XCTAssertEqual(phone.tests[0].results.count, 2)
        // Next time this phone knows who it is.
        XCTAssertEqual(file.match(in: phone)?.id, local.id)
        XCTAssertEqual(file.merge(into: &phone, as: local.id), PersonFile.Counts(unchanged: 1))
        XCTAssertEqual(phone.intakes?.map(\.profileID), [local.id])
    }

    func testFileTypeIsRegistered() throws {
        let types = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]])
        XCTAssertEqual(types.count, 1)
        // The keys Xcode generates must still be there.
        XCTAssertNotNil(Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription"))
        XCTAssertNotNil(Bundle.main.object(forInfoDictionaryKey: "NSFaceIDUsageDescription"))
    }
}

final class SummaryTests: XCTestCase {
    @MainActor
    func testSummaryAndPDF() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = Store(url: url)
        let person = Profile(name: "Alex", sex: .male, birthDate: Date(timeIntervalSince1970: 0))
        store.save(person)
        for (days, value) in [(0.0, 12.0), (200, 20), (400, 60)] {
            store.save(BloodTest(profileID: person.id, date: Date.now.addingTimeInterval(-days * 86_400), country: .germany,
                                 results: [LabResult(markerID: "ferritin", value: value, unit: "µg/L"), LabResult(markerID: "tsh", value: 2, unit: "mIU/L")]))
        }
        store.save(Intake(profileID: person.id, name: "Iron", dose: "50 mg", start: Date.now.addingTimeInterval(-86_400)))
        let summary = DoctorSummary.make(profile: person, store: store, questions: "Do I need tablets?\n\nWhen should I test again?")
        XCTAssertEqual(summary.outside.map(\.name), ["Ferritin"])
        XCTAssertEqual(summary.outside[0].earlier.count, 2)
        XCTAssertTrue(summary.outside[0].earlier[0].hasPrefix("20 ("))
        XCTAssertEqual(summary.normal.map(\.name), ["TSH"])
        XCTAssertEqual(summary.questions.count, 2)
        XCTAssertTrue(summary.taking[0].hasPrefix("Iron, 50 mg (since"))

        let file = try SummaryPDF.make(summary, includesNormal: true)
        defer { try? FileManager.default.removeItem(at: file) }
        let text = try XCTUnwrap(PDFDocument(url: file)?.string)
        for part in ["Ferritin", "Do I need tablets?", "Iron, 50 mg", "TSH"] { XCTAssertTrue(text.contains(part), part) }
    }
}

final class NextTestsTests: XCTestCase {
    private let today = Date(timeIntervalSince1970: 1_780_000_000)

    @MainActor
    private func list(age: Int = 30, diet: Diet = .vegan, _ values: [(String, Double)], daysAgo: Double = 10, taking: [String] = []) -> [NextTest] {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = Store(url: url)
        var person = Profile(name: "Alex", sex: .female, birthDate: today.addingTimeInterval(-(Double(age) + 0.5) * 365.25 * 86_400))
        person.diet = diet
        store.save(person)
        store.save(BloodTest(profileID: person.id, date: today.addingTimeInterval(-daysAgo * 86_400), country: .germany,
                             results: values.map { LabResult(markerID: $0.0, value: $0.1, unit: Catalog.byID[$0.0]!.baseUnit.symbol) }))
        let intakes = taking.map { Intake(profileID: person.id, name: $0, start: today.addingTimeInterval(-86_400)) }
        return NextTests.list(store.latest(for: person), profile: person, intakes: intakes, today: today)
    }

    @MainActor
    func testLowValueIsRepeated() throws {
        let test = try XCTUnwrap(list([("ferritin", 8)]).first)
        XCTAssertEqual(test.id, "iron")
        XCTAssertEqual(test.reason, .outside)
        // Twelve weeks after the test, not after today.
        XCTAssertEqual(try XCTUnwrap(test.due).timeIntervalSince(today) / 86_400, 74, accuracy: 1)
    }

    @MainActor
    func testDangerousValueDoesNotWait() throws {
        let test = try XCTUnwrap(list([("potassium", 7.5)]).first)
        XCTAssertEqual(test.reason, .urgent)
        XCTAssertNil(test.due)
    }

    @MainActor
    func testVeganWithoutB12Result() {
        XCTAssertTrue(list([("tsh", 2)]).contains { $0.markerIDs.contains("b12") && $0.reason == .untested })
        XCTAssertTrue(list([("b12", 400)], daysAgo: 500).contains { $0.markerIDs.contains("b12") && $0.reason == .old })
        XCTAssertFalse(list([("b12", 400)]).contains { $0.markerIDs.contains("b12") })
    }

    @MainActor
    func testMedicinesAgeAndChildren() {
        XCTAssertTrue(list(diet: Diet.none, [("tsh", 2)], taking: ["Metformin 500"]).contains { $0.id == "b12" })
        XCTAssertFalse(list(age: 30, [("tsh", 2)]).contains { $0.id == "cholesterol" })
        XCTAssertTrue(list(age: 40, [("tsh", 2)]).contains { $0.id == "cholesterol" })
        XCTAssertTrue(list(age: 10, [("ferritin", 5)]).isEmpty)
    }

    @MainActor
    func testNothingIsListedTwice() {
        let tests = list(age: 50, [("ferritin", 8), ("hemoglobin", 10), ("b12", 100), ("ldl", 200)], taking: ["Metformin", "Omeprazole"])
        XCTAssertEqual(Set(tests.map(\.id)).count, tests.count)
        let markers = tests.flatMap(\.markerIDs)
        XCTAssertEqual(Set(markers).count, markers.count)
    }
}

final class IntakeAdviceTests: XCTestCase {
    private let today = Date(timeIntervalSince1970: 1_780_000_000)

    /// `taking` holds names and how many days ago each was started. The test was ten days ago.
    @MainActor
    private func list(age: Int = 30, diet: Diet = .vegan, _ values: [(String, Double)], taking: [(String, Double)] = []) -> [IntakeAdvice] {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = Store(url: url)
        var person = Profile(name: "Alex", sex: .male, birthDate: today.addingTimeInterval(-(Double(age) + 0.5) * 365.25 * 86_400))
        person.diet = diet
        store.save(person)
        store.save(BloodTest(profileID: person.id, date: today.addingTimeInterval(-10 * 86_400), country: .germany,
                             results: values.map { LabResult(markerID: $0.0, value: $0.1, unit: Catalog.byID[$0.0]!.baseUnit.symbol) }))
        let intakes = taking.map { Intake(profileID: person.id, name: $0.0, start: today.addingTimeInterval(-$0.1 * 86_400)) }
        return IntakeAdvice.list(store.latest(for: person), profile: person, intakes: intakes, today: today)
    }

    @MainActor
    func testClosedRowsHaveAShortWholeLine() {
        let items = list([("ferritin", 9), ("vitamin_d", 12), ("b12", 400)]) + list(diet: .none, [("zinc", 80)], taking: [("zinc", 30)])
        for item in items where item.verdict != .caution {
            XCTAssertFalse(item.summary.isEmpty, item.id)
            XCTAssertLessThan(item.summary.count, 45, item.summary)
            XCTAssertEqual(item.status != nil, item.markerID != nil, item.id)
        }
        XCTAssertEqual(items.first { $0.id == "iron" }?.status, .low)
    }

    @MainActor
    private func verdict(_ id: String, _ values: [(String, Double)], taking: [(String, Double)] = [], diet: Diet = .vegan) -> IntakeAdvice.Verdict? {
        list(diet: diet, values, taking: taking).first { $0.id == id }?.verdict
    }

    @MainActor
    func testResultAgainstWhatIsTaken() {
        XCTAssertEqual(verdict("iron", [("ferritin", 8)]), .consider)
        XCTAssertEqual(verdict("iron", [("ferritin", 8)], taking: [("Iron", 20)]), .wait)
        XCTAssertEqual(verdict("iron", [("ferritin", 8)], taking: [("Iron", 200)]), .review)
        XCTAssertEqual(verdict("iron", [("ferritin", 900)], taking: [("Iron", 200)]), .review)
        XCTAssertNil(verdict("iron", [("ferritin", 900)]))
        XCTAssertEqual(verdict("iron", [("ferritin", 90)], taking: [("Iron", 200)]), .fine)
        XCTAssertEqual(verdict("iron", [("ferritin", 90)]), .notNeeded)
        // Iron without a test is a reason to ask, and inflammation hides low stores.
        XCTAssertEqual(verdict("iron", [("tsh", 2)], taking: [("Eisen 50 mg", 200)]), .review)
        XCTAssertEqual(verdict("iron", [("ferritin", 90), ("crp", 40)]), .unseen)
    }

    @MainActor
    func testNothingClaimsResultsWithoutATest() {
        for diet in Diet.allCases {
            let items = list(diet: diet, [], taking: [("Iron", 100), ("Euthyrox", 100), ("Folic acid", 100)])
            XCTAssertFalse(items.isEmpty)
            XCTAssertFalse(items.contains { $0.basis == .results }, "\(diet)")
        }
        XCTAssertEqual(list([]).first { $0.id == "b12" }?.basis, .diet)
        XCTAssertEqual(list([("b12", 100)]).first { $0.id == "b12" }?.basis, .results)
    }

    @MainActor
    func testVegansAlwaysNeedB12() {
        XCTAssertEqual(verdict("b12", [("tsh", 2)]), .consider)
        XCTAssertEqual(verdict("b12", [("b12", 500)]), .consider)
        XCTAssertEqual(verdict("b12", [("b12", 500)], diet: Diet.none), .notNeeded)
        XCTAssertEqual(verdict("b12", [("b12", 500)], taking: [("Multivitamin", 300)]), .fine)
        XCTAssertEqual(verdict("omega3", []), .unseen)
        XCTAssertNil(verdict("omega3", [], taking: [("Algae oil", 5)]))
    }

    @MainActor
    func testCautions() {
        func ids(_ values: [(String, Double)], _ names: [String]) -> Set<String> {
            Set(list(values, taking: names.map { ($0, 100) }).filter { $0.verdict == .caution }.map(\.id))
        }
        XCTAssertEqual(ids([("tsh", 2)], ["Euthyrox 75", "Iron"]), ["caution_thyroxine"])
        XCTAssertEqual(ids([("tsh", 2)], ["Marcumar", "Vitamin D3 + K2"]), ["caution_vitamin_k"])
        XCTAssertEqual(ids([("potassium", 5.6)], ["Ramipril"]), ["caution_potassium_high"])
        XCTAssertEqual(ids([("calcium", 2.8)], ["Vitamin D"]), ["caution_calcium_high"])
        XCTAssertEqual(ids([("tsh", 2)], ["Folic acid"]), ["caution_folic_b12"])
        XCTAssertEqual(ids([("tsh", 2)], ["Vitamin D", "Vitamin B12"]), [])
        XCTAssertEqual(Substance.allMatching("Iron + Vitamin C").map(\.id), ["iron", "vitamin_c"])
    }

    @MainActor
    func testNewestB12ResultCounts() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = Store(url: url)
        var person = Profile(name: "Alex", sex: .male, birthDate: Date(timeIntervalSince1970: 500_000_000))
        person.diet = .vegan
        store.save(person)
        person = store.data.profiles[0]
        for (id, value, days) in [("holotc", 20.0, 900.0), ("b12", 500, 10), ("potassium", 6.5, 900)] {
            store.save(BloodTest(profileID: person.id, date: today.addingTimeInterval(-days * 86_400), country: .germany,
                                 results: [LabResult(markerID: id, value: value, unit: Catalog.byID[id]!.baseUnit.symbol)]))
        }
        let intakes = ["Vitamin B12", "Ramipril"].map { Intake(profileID: person.id, name: $0, start: today.addingTimeInterval(-1000 * 86_400)) }
        let items = IntakeAdvice.list(store.latest(for: person), profile: person, intakes: intakes, today: today)
        XCTAssertEqual(items.first { $0.id == "b12" }?.verdict, .fine)
        // A potassium value from years ago is no reason for a warning today.
        XCTAssertFalse(items.contains { $0.verdict == .caution })
    }

    @MainActor
    func testChildrenAndTexts() {
        XCTAssertTrue(list(age: 10, [("ferritin", 5)]).isEmpty)
        for diet in Diet.allCases {
            let items = list(diet: diet, [("ferritin", 5), ("b12", 100), ("vitamin_d", 8), ("zinc", 40)], taking: [("Selenium", 100), ("Biotin", 5)])
            XCTAssertEqual(Set(items.map(\.id)).count, items.count)
            for item in items {
                XCTAssertFalse(item.text.contains("[") || item.text.contains("  "), item.text)
                if diet == .vegan { XCTAssertFalse(item.text.lowercased().contains("fish oil"), item.text) }
            }
        }
    }
}

final class PersonalFactorTests: XCTestCase {
    private func person(_ sex: Sex, _ backgrounds: [Background]? = nil) -> Profile {
        var person = Profile(name: "Alex", sex: sex, birthDate: Date(timeIntervalSince1970: 0))
        person.backgrounds = backgrounds
        return person
    }

    private func ids(_ marker: String, _ status: RangeStatus?, _ person: Profile, age: Int) -> [String] {
        PersonalFactor.of([marker], status: status, profile: person, age: age).map(\.id)
    }

    func testEveryLineIsValid() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "factors", withExtension: "txt"))
        let lines = Catalog.dataLines(try String(contentsOf: url, encoding: .utf8))
        for line in lines {
            let factor = try XCTUnwrap(PersonalFactor.parseLine(line), line)
            for id in factor.markerIDs { XCTAssertNotNil(Catalog.byID[id], "\(factor.id): \(id)") }
            XCTAssertEqual(factor.source.url.scheme, "https", factor.id)
            XCTAssertFalse(factor.text.contains("["), factor.id)
        }
        XCTAssertEqual(Set(PersonalFactor.all.map(\.id)).count, lines.count)
    }

    func testSexAndAge() {
        XCTAssertEqual(ids("ferritin", .low, person(.female), age: 30), ["iron_periods"])
        XCTAssertEqual(ids("ferritin", .low, person(.female), age: 60), ["iron_menopause"])
        XCTAssertEqual(ids("ferritin", .low, person(.male), age: 30), ["iron_men"])
        XCTAssertEqual(ids("folate", nil, person(.female), age: 30), ["folic_acid"])
        XCTAssertEqual(ids("folate", nil, person(.male), age: 30), [])
        XCTAssertEqual(ids("tsh", .high, person(.male), age: 40), [])
        XCTAssertEqual(ids("tsh", .high, person(.male), age: 75), ["tsh_age"])
        XCTAssertEqual(ids("ferritin", .low, person(.female), age: 12), [])
    }

    func testBackgroundOnlyIfGiven() {
        for factor in PersonalFactor.all where !factor.backgrounds.isEmpty {
            for status in [.low, .high, .normal, nil] as [RangeStatus?] {
                for marker in factor.markerIDs { XCTAssertFalse(ids(marker, status, person(factor.sex ?? .male), age: 40).contains(factor.id), factor.id) }
            }
        }
        XCTAssertEqual(ids("neutrophils", .low, person(.male, [.eastAsian, .black]), age: 40), ["neutrophils"])
        XCTAssertEqual(ids("vitamin_d", nil, person(.male, [.southAsian]), age: 70), ["vitamin_d_skin", "vitamin_d_age"])
    }

    func testBackgroundIsSavedAndOldPeopleStillOpen() throws {
        let saved = person(.female, [.southAsian, .northernEuropean])
        XCTAssertEqual(try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(saved)), saved)
        let old = try JSONEncoder().encode(person(.male))
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("backgrounds"))
        XCTAssertNil(try JSONDecoder().decode(Profile.self, from: old).backgrounds)
    }

    func testRecommendationsUseThem() {
        let today = Date(timeIntervalSince1970: 1_780_000_000)
        func born(_ age: Double, _ sex: Sex, _ backgrounds: [Background]? = nil) -> Profile {
            var person = Profile(name: "Alex", sex: sex, birthDate: today.addingTimeInterval(-(age + 0.5) * 365.25 * 86_400))
            person.diet = Diet.none
            person.backgrounds = backgrounds
            return person
        }
        func advice(_ person: Profile) -> [String] { IntakeAdvice.list([], profile: person, intakes: [], today: today).filter { $0.basis == .person }.map(\.id) }
        XCTAssertEqual(advice(born(30, .male)), [])
        XCTAssertEqual(advice(born(30, .female)), ["folic_acid"])
        XCTAssertEqual(advice(born(30, .male, [.black])), ["vitamin_d"])
        XCTAssertEqual(advice(born(70, .male)), ["b12", "vitamin_d"])

        func next(_ person: Profile) -> Set<String> { Set(NextTests.list([], profile: person, intakes: [], today: today).map(\.id)) }
        XCTAssertTrue(next(born(47, .male)).contains("psa"))
        XCTAssertFalse(next(born(43, .male)).contains("psa"))
        XCTAssertTrue(next(born(55, .male)).contains("psa"))
        XCTAssertFalse(next(born(55, .female)).contains("psa"))
        XCTAssertTrue(next(born(28, .female, [.southAsian])).contains("sugar"))
        XCTAssertFalse(next(born(28, .female)).contains("sugar"))
        XCTAssertTrue(next(born(40, .female)).isSuperset(of: ["hepatitis", "lpa"]))
    }
}

final class ReportFileTests: XCTestCase {
    @MainActor
    private func makeStore() -> Store { Store(url: URL.temporaryDirectory.appending(path: "\(UUID().uuidString)/vialog.json")) }

    @MainActor
    private func fill(_ store: Store) throws -> (Profile, BloodTest, Attachment) {
        let person = Profile(name: "Alex", sex: .male, birthDate: Date(timeIntervalSince1970: 0))
        store.save(person)
        let attachment = Attachment(kind: .pdf)
        try store.reports.write(Data("report".utf8), for: attachment)
        var test = BloodTest(profileID: person.id, date: .now, country: .germany, results: [LabResult(markerID: "ferritin", value: 50, unit: "µg/L")])
        test.attachments = [attachment]
        store.save(test)
        return (person, store.data.tests[0], attachment)
    }

    @MainActor
    func testDeletingATestDeletesItsReport() throws {
        let store = makeStore()
        let (_, test, attachment) = try fill(store)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.reports.url(attachment).path))
        store.delete(test)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.reports.url(attachment).path))
    }

    @MainActor
    func testBackupBringsReportsBack() throws {
        let store = makeStore()
        let (_, _, attachment) = try fill(store)
        var data = store.data
        data.reportFiles = store.reports.contents(of: data.attachments)
        let file = try Backup.encrypt(data, password: "long enough", iterations: 1000)
        let other = makeStore()
        try other.restore(Backup.decrypt(file, password: "long enough"))
        XCTAssertEqual(try Data(contentsOf: other.reports.url(attachment)), Data("report".utf8))
        // The files must not end up in the app's own data as well.
        XCTAssertNil(other.data.reportFiles)
    }

    @MainActor
    func testReportsAreSharedOnlyWhenChosen() throws {
        let store = makeStore()
        let (person, test, attachment) = try fill(store)
        let without = PersonFile(profile: person, data: store.data)
        XCTAssertNil(without.tests[0].attachments)
        let other = makeStore()
        XCTAssertEqual(try other.add(without, as: nil), PersonFile.Counts(added: 1))
        let with = PersonFile(profile: person, data: store.data, reportFiles: store.reports.contents(of: [attachment]))
        _ = try other.add(with, as: nil)
        XCTAssertEqual(other.data.tests[0].attachments, [attachment])
        XCTAssertEqual(try Data(contentsOf: other.reports.url(attachment)), Data("report".utf8))
        // Sending it again without reports keeps the one already there.
        _ = try other.add(without, as: nil)
        XCTAssertEqual(other.data.tests[0].attachments, [attachment])
        XCTAssertEqual(other.data.tests[0].id, test.id)
    }

    @MainActor
    func testUnusedFilesAreRemovedAtStart() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString)/vialog.json")
        let store = Store(url: url)
        let (_, _, attachment) = try fill(store)
        let unused = Attachment(kind: .jpg)
        try store.reports.write(Data("x".utf8), for: unused)
        let reopened = Store(url: url)
        XCTAssertTrue(FileManager.default.fileExists(atPath: reopened.reports.url(attachment).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: reopened.reports.url(unused).path))
    }
}

final class ComparisonTests: XCTestCase {
    @MainActor
    func testColumnsAndGaps() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = Store(url: url)
        let person = Profile(name: "Alex", sex: .male, birthDate: Date(timeIntervalSince1970: 0))
        store.save(person)
        store.save(BloodTest(profileID: person.id, date: .now, country: .germany, results: [LabResult(markerID: "ferritin", value: 80, unit: "µg/L")]))
        store.save(BloodTest(profileID: person.id, date: Date.now.addingTimeInterval(-90 * 86_400), country: .germany,
                             results: [LabResult(markerID: "ferritin", value: 10, unit: "µg/L"), LabResult(markerID: "tsh", value: 2, unit: "mIU/L")]))
        let table = Comparison.make(profile: person, store: store)
        XCTAssertEqual(table.tests.count, 2)
        let ferritin = try XCTUnwrap(table.rows.first { $0.id == "ferritin" })
        XCTAssertEqual(ferritin.cells.map { $0?.text }, ["80", "10"])
        XCTAssertTrue(ferritin.isEverOutside)
        let tsh = try XCTUnwrap(table.rows.first { $0.id == "tsh" })
        XCTAssertNil(tsh.cells[0])
        XCTAssertFalse(tsh.isEverOutside)
    }
}

/// The layout of a long Indian hospital report. All values and names of people are made up.
final class LongReportTests: XCTestCase {
    struct Blood {
        let cells: [String], id: String, value: Double, unit: String, low: Double?, high: Double?
        init(_ cells: [String], _ id: String, _ value: Double, _ unit: String, _ low: Double?, _ high: Double?) {
            (self.cells, self.id, self.value, self.unit, self.low, self.high) = (cells, id, value, unit, low, high)
        }
    }

    struct Urine {
        let cells: [String], id: String, finding: Finding?, text: String?, value: Double?
        init(_ cells: [String], _ id: String, _ finding: Finding?, _ text: String?, _ value: Double?) {
            (self.cells, self.id, self.finding, self.text, self.value) = (cells, id, finding, text, value)
        }
    }

    /// Result, unit and range as printed, and what the app should read.
    static let blood: [Blood] = [
        Blood(["IMMUNOGLOBULIN IgG", "1111", "mg/dL", "650-1500 mg/dL", "TURBIDOMETRIC"], "igg", 1111, "mg/dL", 650, 1500),
        Blood(["Creatinine", "0.81", "mg/dL", "Male 0.6-1.4", "MODIFIED JAFFES"], "creatinine", 0.81, "mg/dL", 0.6, 1.4),
        Blood(["e-GFR (Estimated Glomerular Filtration", "101", "mL/min/1.73m2", "≥ 90 Normal or high", "CALCULATED"], "egfr", 101, "mL/min", 90, nil),
        Blood(["Transferrin Saturation %", "33.3", "%", "15-50", "CALCULATED"], "tsat", 33.3, "%", 15, 50),
        Blood(["TIBC (total Iron Binding Capacity)", "333", "µg/dl", "250-400", "COLORIMETRIC"], "tibc", 333, "µg/dL", 250, 400),
        Blood(["Glycosylated Haemoglobin (HbA1c)", "5.1", "%", "4.2 -5.60", "HPLC (NGSP)"], "hba1c", 5.1, "%", 4.2, 5.6),
        Blood(["Estimated Average Glucose (eAG)", "100", "mg/dl"], "eag", 100, "mg/dL", nil, nil),
        Blood(["Urea", "22.2", "mg/dL", "<50 Years 12-42", "UV-GLDH KINETIC"], "urea", 22.2, "mg/dL", 12, 42),
        Blood(["BUN / Creatinine Ratio", "12.8", "10.1-20.2", "CALCULATED"], "bun_creatinine", 12.8, "ratio", 10.1, 20.2),
        Blood(["Uric Acid", "5.5", "mg/dL", "Serum-3.3-7.1", "URICASE"], "uric_acid", 5.5, "mg/dL", 3.3, 7.1),
        Blood(["Protein", "7.1", "g/dL", "6.1-8.1", "BIURET"], "protein", 7.1, "g/dL", 6.1, 8.1),
        Blood(["Globulin", "2.6", "gm/dL", "2.1-3.6", "CALCULATED"], "globulin", 2.6, "g/dL", 2.1, 3.6),
        Blood(["A:G Ratio", "1.7", "1.1-2.1", "CALCULATED"], "ag_ratio", 1.7, "ratio", 1.1, 2.1),
        Blood(["HDL Cholesterol (Good Cholesterol)", "55", "mg/dL", "38.0-62.0", "DIRECT"], "hdl", 55, "mg/dL", 38, 62),
        Blood(["TC / HDL Cholesterol Ratio", "4.4", "1-5", "CALCULATED"], "tc_hdl", 4.4, "ratio", 1, 5),
        Blood(["LDL / HDL Ratio", "1.9", "< 3.6", "CALCULATED"], "ldl_hdl", 1.9, "ratio", nil, 3.6),
        Blood(["PC", "97.00", "%", "MECHANICAL"], "pt_percent", 97, "%", nil, nil),
        Blood(["PTT (Partial Thromboplastin Time),", "31.00", "Secs", "MECHANICAL"], "aptt", 31, "s", nil, nil),
        Blood(["Polymorphs (Neutrophils )", "55", "%", "42-72", "DC DETECTION"], "neutrophils_pct", 55, "%", 42, 72),
        Blood(["Lymphocytes", "33", "%", "22-42", "DC DETECTION"], "lymphocytes_pct", 33, "%", 22, 42),
        Blood(["Basophils", "1", "%", "< 1-2", "DC DETECTION"], "basophils_pct", 1, "%", nil, 2),
        Blood(["RDW-SD", "44", "fL", "36-52", "CALCULATED"], "rdw_sd", 44, "fL", 36, 52),
        Blood(["Platelet Count", "2.22", "LACS/cu mm", "1.4-4.2", "DC DETECTION"], "platelets", 2.22, "lakh/µL", 1.4, 4.2),
        Blood(["P-LCR (Platelet Large Cell Ratio)", "22", "%", "12-44", "CALCULATED"], "p_lcr", 22, "%", 12, 44),
        Blood(["PCT (Platelet Hematocrit)", "0.222", "%", "0.110-0.280", "PULSE HEIGHT"], "plateletcrit", 0.222, "%", 0.11, 0.28),
        Blood(["PCV (HCT)", "44.4", "%", "38-52", "RBC PULSE LIGHT"], "hematocrit", 44.4, "%", 38, 52),
        Blood(["T3, Total (tri-iodothyronine)", "111", "ng/dl", "70.5–200.5", "CLIA"], "t3", 111, "ng/dL", 70.5, 200.5),
        Blood(["TSH (Thyroid Stimulating Hormone)", "2.345", "µIU/mL", "0.3 - 5.0", "CLIA"], "tsh", 2.345, "mIU/L", 0.3, 5),
        Blood(["HBsAg Australia Antigen", "0.22", "IU/mL", "<1.1 Non Reactive", "CLIA"], "hbsag_iu", 0.22, "IU/mL", nil, 1.1)
    ]

    static let urine: [Urine] = [
        Urine(["Color", "PALE YELLOW", "Pale Yellow", "VISUAL"], "u_color", nil, "Pale yellow", nil),
        Urine(["Specific Gravity", "1.015", "1.003-1.033", "PKA CHANGE"], "u_sg", nil, nil, 1.015),
        Urine(["Reaction PH", "Acidic ( 6.5 )", "4.5-8.0", "DOUBLE INDICATOR"], "u_ph", nil, nil, 6.5),
        Urine(["Appearance", "CLEAR"], "u_appearance", nil, "Clear", nil),
        Urine(["Protein", "ABSENT", "mg %", "< 11 Absent", "TETRA"], "u_protein", .nonReactive, nil, nil),
        Urine(["Sugar", "PRESENT (++)", "gms%", "< 0.2 (+)", "GLUCOSE OXIDASE"], "u_glucose", .reactive, nil, nil),
        Urine(["Ketone.", "TRACE", "mmol/L", "0.4 (Trace)", "ROTHERAS"], "u_ketones", .borderline, nil, nil),
        Urine(["Bilirubin", "ABSENT", "ABSENT", "DIAZONIUM SALT"], "u_bilirubin", .nonReactive, nil, nil),
        Urine(["Urobilinogen(1:20 dilution)", "ABSENT", "ABSENT", "EHRLICHS"], "u_urobilinogen", .nonReactive, nil, nil),
        Urine(["Blood", "ABSENT", "ABSENT", "BENZIDINE"], "u_blood", .nonReactive, nil, nil),
        Urine(["Epithelial cells", "2-3/h.p.f", "cells/hpf", "0.0-5.0", "MICROSCOPY"], "u_epithelial", nil, "2-3", 3),
        Urine(["RBCs", "ABSENT", "RBC/hpf", "0.0-2.0", "MICROSCOPY"], "u_rbc", .nonReactive, nil, nil),
        Urine(["Cast", "ABSENT", "ABSENT", "MICROSCOPY"], "u_casts", .nonReactive, nil, nil)
    ]

    /// Pages of explanations around the results.
    private static let notes = [
        "Age/Gender : 38 Y 4 M / Male  Collected : 04/Nov/2026 08:30AM", "Test Name  Result  Unit  Bio. Ref. Interval  Method",
        "HbA1c levels of 6.5 % are used for the diagnosis, and the values should be below 7.0 % in most patients.",
        "The fibrinogen is raised in patients with levels above 400 mg/dl", "Low  <100  <130", "Very High  <70  <100", "Control Value  29.00  Secs  29 Sec.  MECHANICAL"
    ]

    static var rows: [String] {
        var rows = notes
        rows += blood.map { $0.cells.joined(separator: "  ") }
        rows += ["Vitamin D(25 hydroxy)  44.4  ng/ml  0-20 Deficiency  CLIA", "Sample:Serum  20-30 Insufficiency", "30-100 Sufficiency", "> 100 Toxicity"]
        rows += notes
        rows += ["DEPARTMENT OF CLINICAL PATHOLOGY", "COMPLETE URINE EXAMINATION (CUE), URINE"]
        rows += urine.map { $0.cells.joined(separator: "  ") }
        rows += ["DEPARTMENT OF BIOCHEMISTRY", "Bilirubin (Total)  0.66  mg/dL  0-1.1  DIAZO"]
        return rows
    }

    private func check(_ read: (results: [ParsedResult], unread: [String]), file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(read.unread, [], file: file, line: line)
        var expected = Self.blood.map(\.id)
        expected.append("vitamin_d")
        expected += Self.urine.map(\.id)
        expected.append("bilirubin")
        XCTAssertEqual(read.results.map(\.markerID), expected, file: file, line: line)
        let found = Dictionary(read.results.map { ($0.markerID, $0) }, uniquingKeysWith: { first, _ in first })
        for row in Self.blood {
            XCTAssertEqual(found[row.id]?.value, row.value, row.id, file: file, line: line)
            XCTAssertEqual(found[row.id]?.unit, row.unit, row.id, file: file, line: line)
            XCTAssertEqual(found[row.id]?.labRange, row.low == nil && row.high == nil ? nil : ValueRange(low: row.low, high: row.high), row.id, file: file, line: line)
            XCTAssertNil(found[row.id]?.warning, row.id, file: file, line: line)
            XCTAssertNil(found[row.id]?.finding, row.id, file: file, line: line)
        }
        XCTAssertEqual(found["vitamin_d"]?.labRange, ValueRange(low: 30, high: 100), file: file, line: line)
        for row in Self.urine {
            XCTAssertEqual(found[row.id]?.finding, row.finding, row.id, file: file, line: line)
            XCTAssertEqual(found[row.id]?.text, row.text, row.id, file: file, line: line)
            XCTAssertEqual(found[row.id]?.hasNumber, row.value != nil, row.id, file: file, line: line)
            if let value = row.value { XCTAssertEqual(found[row.id]?.value, value, row.id, file: file, line: line) }
        }
    }

    func testEveryRowIsRead() {
        for country in LabCountry.allCases {
            check(LabParser.read(Self.rows.map { ScannedLine(text: $0) }, country: country, sex: .male, markers: Catalog.markers))
        }
    }

    /// Counts as "10~9/L", names that touch the value, and limits of infection tests in rows of their own.
    func testReportOfAnIndianHospitalChain() {
        let rows = [
            "Laboratory Investigation Report", "Date  03/Nov/2026  Unit  Bio Ref Interval", "Random Glucose  99.9  mg/dl  70 - 139", "Hexokinase",
            "Total Leucocyte Count (TLC) 5.55  10~9/L  4.1-10.2", "Electrical Impedance", "RBC Count  4.44  10~12/L  4.4-5.6",
            "Platelet Count  222  10~9/L  151-409", "Absolute Lymphocyte Count 2.65  10~9/L  1.1-3.1", "Absolute Basophil Count  0.033  10~9/L  0.01-0.1",
            "HBsAg  Non Reactive", "CLIA", "HBsAg Test Value  0.333", "CLIA", "Ref. Range", "Negative  < 0.80", "Borderline  0.80 - < 1.1", "Positive  > =1.1",
            "HIV (I and II)  Non Reactive", "HIV(I and II) Test Value  0.22  S/CO", "Ref. Range", "Negative  < 0.80", "Borderline  0.80 - 1.1", "Positive  > 1.1",
            "immunodeficiency virus type 1 and/or type 2 (HIV-1/HIV-2) in human serum or plasma.",
            "Test Performed at :1234 - Example Medical Centre Limited, Example Road"
        ].map { ScannedLine(text: $0) }
        for country in LabCountry.allCases {
            let read = LabParser.read(rows, country: country, sex: .male, markers: Catalog.markers)
            XCTAssertEqual(read.unread, [])
            XCTAssertEqual(read.results.compactMap(\.warning), [])
            XCTAssertEqual(read.results.map(\.markerID), ["glucose_random", "wbc", "rbc", "platelets", "lymphocytes", "basophils", "hbsag", "hiv_screen"])
            XCTAssertEqual(read.results.map(\.value), [99.9, 5.55, 4.44, 222, 2.65, 0.033, 0.333, 0.22])
            XCTAssertEqual(read.results.map(\.unit), ["mg/dL", "10⁹/L", "10¹²/L", "10⁹/L", "10⁹/L", "10⁹/L", "S/CO", "S/CO"])
            XCTAssertEqual(read.results.map(\.labRange), [
                ValueRange(low: 70, high: 139), ValueRange(low: 4.1, high: 10.2), ValueRange(low: 4.4, high: 5.6), ValueRange(low: 151, high: 409),
                ValueRange(low: 1.1, high: 3.1), ValueRange(low: 0.01, high: 0.1), ValueRange(low: nil, high: 0.8), ValueRange(low: nil, high: 0.8)
            ])
            XCTAssertEqual(read.results.suffix(2).map(\.finding), [.nonReactive, .nonReactive])
        }
        XCTAssertEqual(ReportInfo.find(in: rows).place, "Example Medical Centre Limited")
    }

    /// German labs mark low and high results with signs before the number.
    func testMarksBeforeTheResult() {
        for mark in ["--", "-- ", "-  ", "—  ", "+  ", "++  ", "!  ", "*  "] {
            let rows = ["25-Hydroxy-Vitamin-D i.S.  (CMIA)  \(mark)28.5  ng/ml  31 - 99", "Vitamin D (25-OH) Mangel."].map { ScannedLine(text: $0) }
            let read = LabParser.read(rows, country: .germany, markers: Catalog.markers)
            XCTAssertEqual(read.results, [ParsedResult(markerID: "vitamin_d", value: 28.5, unit: "ng/mL", labRange: ValueRange(low: 31, high: 99))], mark)
            XCTAssertEqual(read.unread, [], mark)
        }
    }

    /// Some labs forbid copying from their PDF. The page must be readable all the same, if need be from its picture.
    @MainActor
    func testPDFThatForbidsCopying() async throws {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextOwnerPassword as String: "example", kCGPDFContextAllowsCopying as String: false]
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842), format: format).pdfData { context in
            context.beginPage()
            let rows = [["Vitamin B12 i.S.", "(CMIA)", "333", "pg/ml", "191 - 663"], ["25-Hydroxy-Vitamin-D i.S.", "(CMIA)", "-- 28.5", "ng/ml", "31 - 99"]]
            for (index, row) in rows.enumerated() {
                for (cell, x) in zip(row, [40, 200, 280, 360, 460] as [CGFloat]) {
                    (cell as NSString).draw(at: CGPoint(x: x, y: 300 + CGFloat(index) * 18), withAttributes: [.font: UIFont.systemFont(ofSize: 10), .foregroundColor: UIColor.black])
                }
            }
        }
        let scan: ScanResult
        do { scan = try await ReportScanner.read([.file(data)]) } catch { throw XCTSkip("Text recognition is not available here: \(error)") }
        print("LOCKEDPDF", scan.lines.map(\.text))
        if scan.lines.isEmpty { throw XCTSkip("Text recognition returned nothing here") }
        let results = LabParser.parse(scan.lines, country: .germany)
        XCTAssertEqual(results.map(\.markerID), ["b12", "vitamin_d"])
        XCTAssertEqual(results.map(\.value), [333, 28.5])
        XCTAssertEqual(results.map(\.labRange), [ValueRange(low: 191, high: 663), ValueRange(low: 31, high: 99)])
    }

    func testRangeFitsTheSex() {
        func range(_ rows: [String], _ sex: Sex) -> ValueRange? {
            LabParser.parse(rows.map { ScannedLine(text: $0) }, country: .india, sex: sex).first?.labRange
        }
        XCTAssertEqual(range(["Creatinine  0.81  mg/dL  Male 0.6-1.4"], .male), ValueRange(low: 0.6, high: 1.4))
        // The app's own range is used instead.
        XCTAssertNil(range(["Creatinine  0.81  mg/dL  Male 0.6-1.4"], .female))
        let both = ["Haemoglobin  14.1  g/dl  Male : 13.1-17.1", "Female : 12.1-15.1"]
        XCTAssertEqual(range(both, .male), ValueRange(low: 13.1, high: 17.1))
        XCTAssertEqual(range(both, .female), ValueRange(low: 12.1, high: 15.1))
    }

    func testUrineIsNeverTakenForBlood() {
        let urine = ["COMPLETE URINE EXAMINATION", "Protein  25  mg/dl", "Glucose  Negative", "RBC  0-1/hpf"]
        XCTAssertEqual(LabParser.parse(urine.map { ScannedLine(text: $0) }, country: .india).map(\.markerID), ["u_protein", "u_glucose", "u_rbc"])
        XCTAssertFalse(LabParser.parse([ScannedLine(text: "Protein  7.1  g/dL  6.1-8.1")], country: .india).contains { $0.markerID.hasPrefix("u_") })
    }

    /// A PDF from a lab's computer holds the letters themselves, so they are taken from there.
    @MainActor
    func testTextInsideAPDF() async throws {
        let bounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        let rows = Self.rows
        let data = UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            for start in stride(from: 0, to: rows.count, by: 38) {
                context.beginPage()
                for (index, row) in rows[start..<min(start + 38, rows.count)].enumerated() {
                    let cells = row.components(separatedBy: "  ")
                    let columns: [CGFloat] = cells.count > 1 ? [30, 250, 320, 390, 495] : [30]
                    for (cell, x) in zip(cells, columns) {
                        (cell as NSString).draw(at: CGPoint(x: x, y: 40 + CGFloat(index) * 20), withAttributes: [.font: UIFont.systemFont(ofSize: 8), .foregroundColor: UIColor.black])
                    }
                }
            }
        }
        let page = try XCTUnwrap(PDFDocument(data: data)?.page(at: 0))
        let text = ReportScanner.textRows(of: page)
        print("PDFTEXT", text.map(\.text))
        XCTAssertTrue(ReportLayout.isReadable(text))
        let scan = try await ReportScanner.read([.file(data)])
        check(LabParser.read(scan.lines, country: .germany, sex: .male, markers: Catalog.markers))
    }

    func testPrintedTextIsKept() throws {
        let counted = try XCTUnwrap(LabParser.parse(["URINE EXAMINATION", "Pus cells  0-2/hpf", "Color  Straw"].map { ScannedLine(text: $0) }, country: .india).first)
        var draft = DraftResult(counted)
        XCTAssertEqual(draft.result()?.valueText, "0-2")
        XCTAssertEqual(draft.result()?.value, 2)
        draft.value = "4"
        draft.text = nil
        XCTAssertEqual(draft.result()?.valueText, "4")
        let color = DraftResult(LabResult(markerID: "u_color", value: 0, unit: "text", isWordOnly: true, text: "Straw"))
        XCTAssertEqual(color.result()?.isWordOnly, true)
        XCTAssertEqual(color.result()?.text, "Straw")
        let marker = try XCTUnwrap(Catalog.byID["u_color"])
        let profile = Profile(name: "Alex", sex: .male, birthDate: .distantPast)
        XCTAssertEqual(Evaluation.of(try XCTUnwrap(color.result()), marker: marker, profile: profile, date: .now).text(in: marker.baseUnit), "Straw")
    }

    func testWordsBecomeCells() {
        func word(_ text: String, _ x: CGFloat, _ width: CGFloat, _ y: CGFloat = 100) -> ReportLayout.Piece { .init(text: text, confidence: 1, box: CGRect(x: x, y: y, width: width, height: 10)) }
        let words = [word("Uric", 10, 18), word("Acid", 31, 20), word("Acid", 31.4, 20), word("5.5", 200, 15), word("mg/dL", 260, 30), word("Urea", 10, 20, 80)]
        XCTAssertEqual(ReportLayout.rows(fromWords: words).map(\.text), ["Uric Acid  5.5  mg/dL", "Urea"])
        XCTAssertFalse(ReportLayout.isReadable([ScannedLine(text: String(repeating: "\u{FFFD}", count: 200))]))
        XCTAssertFalse(ReportLayout.isReadable([]))
    }
}

final class ImportReportTests: XCTestCase {
    private let rows = [
        "Example Diagnostics Ltd", "Patient Name : Alex Sample", "Herrn Sample, Musterstrasse 1", "12345 Musterstadt", "Sample, Alex",
        "Collected 04/11/2026  SID 123456789", "Vitamin B12  333  pg/ml  191 - 663", "Something Unknown  4.4  mg/dl  1.1 - 9.9"
    ]

    private func report(showsNumbers: Bool) -> String {
        ImportReport(lines: rows.map { ScannedLine(text: $0) }, sources: [.init(note: "page 1", rows: rows.count)], country: .germany, sex: .male,
                     markers: Catalog.markers, names: ["Alex Sample"], version: "1").text(showsNumbers: showsNumbers)
    }

    func testExplanationsAndPhoneNumbersAreNotResults() {
        let rows = [
            "Category  GFR (ml/min/1.73 sq.m)  Terms",
            "CKD-eGFR <30 ml/min",
            "Decreased GFR GFR <60 ml/min/1.73 sq.m",
            "e-GFR (Estimated Glomerular Filtration Rate)  84  mL/min/1.73m2  > 90",
            "URINE EXAMINATION, ROUTINE",
            "Ph: 0000000,0000000",
            "Reaction PH  6.5  5.0-8.0"
        ]
        let read = LabParser.read(rows.map { ScannedLine(text: $0) }, country: .india, markers: Catalog.markers)
        XCTAssertEqual(read.results.map(\.markerID), ["egfr", "u_ph"])
        XCTAssertEqual(read.results.map(\.value), [84, 6.5])
    }

    func testPersonalDetailsAreLeftOut() {
        for shows in [true, false] {
            let text = report(showsNumbers: shows)
            for secret in ["Alex", "Musterstrasse", "Musterstadt", "123456789", "04/11/2026"] {
                XCTAssertFalse(text.contains(secret), "\(secret) in \(text)")
            }
        }
    }

    func testShowsWhatWasReadAndWhatWasNot() {
        let full = report(showsNumbers: true)
        XCTAssertTrue(full.contains("b12 | 333 | pg/mL | range 191..663"), full)
        XCTAssertTrue(full.contains("Something Unknown  4.4  mg/dl  1.1 - 9.9\n   => NOT READ"), full)
        let masked = report(showsNumbers: false)
        XCTAssertTrue(masked.contains("Vitamin B12  999  pg/ml  999 - 999"), masked)
        XCTAssertTrue(masked.contains("b12 | 999 | pg/mL | range 999..999"), masked)
        XCTAssertFalse(masked.contains("333"), masked)
    }
}

final class ReportInfoTests: XCTestCase {
    private let today = Date(timeIntervalSince1970: 1_798_000_000) // 22 December 2026

    private func find(_ rows: [String]) -> ReportInfo { ReportInfo.find(in: rows.map { ScannedLine(text: $0) }, today: today) }
    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Date.noonCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    func testDates() {
        XCTAssertEqual(find(["Geb.: 01.05.1988", "Eingang: 05.11.2026", "Abnahme: 04.11.2026 08:30", "Befund vom 06.11.2026"]).date, day(2026, 11, 4))
        XCTAssertEqual(find(["Date  05/Nov/2026  Unit  Bio Ref Interval"]).date, day(2026, 11, 5))
        XCTAssertEqual(find(["Collected  Received  Reported", "3 March 2026  4 March 2026  4 March 2026"]).date, day(2026, 3, 3))
        XCTAssertEqual(find(["Probenentnahme 7.3.26"]).date, day(2026, 3, 7))
        XCTAssertEqual(find(["Sample date 2026-02-28"]).date, day(2026, 2, 28))
        // Not a date, in the future, impossible, or not clear which.
        XCTAssertNil(find(["Hämoglobin 14,8 g/dl 13.5-17.5", "Kalium 4,1 3.5-5.1"]).date)
        XCTAssertNil(find(["Datum 31.12.2027", "Datum 31.02.2026"]).date)
        XCTAssertNil(find(["DOB 03/04/1990"]).date)
        XCTAssertNil(find(["Seite 1  03.04.2026", "Seite 2  05.04.2026"]).date)
    }

    func testPlaces() {
        XCTAssertEqual(find(["Laborbefund", "MVZ Musterstadt", "Hämoglobin 14,8 g/dl"]).place, "MVZ Musterstadt")
        XCTAssertEqual(find(["Example Diagnostics Ltd"]).place, "Example Diagnostics Ltd")
        XCTAssertNil(find(["Laboratory Report", "Department of Haematology", "Hospital"]).place)
    }

    func testDayStaysTheSameInEveryCountry() {
        let zones = ["Europe/Berlin", "Europe/London", "Asia/Kolkata"].map { TimeZone(identifier: $0)! }
        let saved = Date.now.asDay
        XCTAssertEqual(saved.asDay, saved)
        let days = zones.map { zone -> Int in
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            return calendar.component(.day, from: saved)
        }
        XCTAssertEqual(Set(days), [Calendar(identifier: .gregorian).component(.day, from: .now)])
    }
}

final class ValueCheckTests: XCTestCase {
    func testLostDecimalPoint() throws {
        func problem(_ id: String, _ value: Double) throws -> String? { LabParser.problem(value, for: try XCTUnwrap(Catalog.byID[id])) }
        for (id, value) in [("hemoglobin", 148.0), ("potassium", 42), ("sodium", 14), ("mcv", 9)] {
            XCTAssertNotNil(try problem(id, value), id)
        }
        // Really high or low values must not be called typing errors.
        for (id, value) in [("hemoglobin", 7.0), ("potassium", 6.8), ("ferritin", 8), ("glucose", 280), ("creatinine", 2.5), ("basophils", 0), ("crp", 45)] {
            XCTAssertNil(try problem(id, value), id)
        }
    }

    func testResultsPrintedAsLimits() {
        XCTAssertEqual(LabParser.parse([ScannedLine(text: "CRP  < 0,6  mg/l  < 5")], country: .germany).first?.bound, .below)
        XCTAssertEqual(ValueRange(high: 5).status(of: 0.6, bound: .below), .normal)
        XCTAssertEqual(ValueRange(low: 60).status(of: 90, bound: .above), .normal)
        XCTAssertEqual(ValueRange(low: 30, high: 400).status(of: 5, bound: .below), .low)
        XCTAssertEqual(ValueRange(low: 4, high: 20).status(of: 10, bound: .below), .unknown)
        XCTAssertEqual(ValueRange(high: 5).status(of: 6, bound: .above), .high)
        var draft = DraftResult(LabResult(markerID: "crp", value: 0.6, unit: "mg/L", bound: .below))
        XCTAssertEqual(draft.result()?.bound, .below)
        XCTAssertTrue(draft.result()?.valueText.hasPrefix("< ") == true)
        draft.bound = nil
        XCTAssertNil(draft.result()?.bound)
    }

    func testCheckedValueIsNotAskedAboutAgain() throws {
        let marker = try XCTUnwrap(Catalog.byID["hemoglobin"])
        var draft = DraftResult(marker: marker, country: .germany)
        draft.value = "148"
        draft.recheck(marker)
        XCTAssertEqual(draft.warning, LabParser.lostDecimal)
        draft.confirm()
        draft.recheck(marker)
        XCTAssertNil(draft.warning)
        draft.value = "149"
        draft.recheck(marker)
        XCTAssertEqual(draft.warning, LabParser.lostDecimal)
    }
}

final class UnreadRowTests: XCTestCase {
    func testRowsThatWereNotReadAreListed() throws {
        let rows = ["Testosteronoid X  4,2  ng/ml  1,0 - 6,0", "Kalium  4,1  mmol/l  3,5 - 5,1", "Tel. 030 123 456/78", "Seite 1 von 2 1 - 2", "Dr. Example"]
        let read = LabParser.read(rows.map { ScannedLine(text: $0) }, country: .germany, markers: Catalog.markers)
        XCTAssertTrue(read.results.contains { $0.markerID == "potassium" })
        XCTAssertFalse(read.unread.contains { !$0.hasPrefix("Testosteronoid") }, "\(read.unread)")

        // Choosing the marker by hand still reads the number, unit and range.
        let marker = try XCTUnwrap(Catalog.byID["ferritin"])
        let result = try XCTUnwrap(LabParser.parse("Speichereisen XY  22  µg/l  30 - 400", as: marker, country: .germany))
        XCTAssertEqual(result.markerID, "ferritin")
        XCTAssertEqual(result.value, 22)
        XCTAssertEqual(result.labRange, ValueRange(low: 30, high: 400))
    }
}

final class PersonTests: XCTestCase {
    private let today = Date(timeIntervalSince1970: 1_780_000_000)
    private func person(_ sex: Sex = .female) -> Profile { Profile(name: "Robin", sex: sex, birthDate: Date(timeIntervalSince1970: 600_000_000)) }

    func testPregnancySwitchesRangesAndAdviceOff() throws {
        let marker = try XCTUnwrap(Catalog.byID["hemoglobin"])
        let robin = person()
        let result = LabResult(markerID: "hemoglobin", value: 11.2, unit: "g/dL")
        XCTAssertEqual(Evaluation.of(result, marker: marker, profile: robin, date: today).status, .low)
        let evaluation = Evaluation.of(result, marker: marker, profile: robin, date: today, isPregnant: true)
        XCTAssertEqual(evaluation.status, .unknown)
        let test = BloodTest(profileID: robin.id, date: today, country: .germany, results: [result], isPregnant: true)
        let assessment = Assessment.of(HistoryPoint(test: test, result: result, marker: marker, evaluation: evaluation), previous: nil, profile: robin)
        XCTAssertTrue(assessment.steps.isEmpty)
        XCTAssertTrue(assessment.text.contains("pregnancy"))

        var expecting = robin
        expecting.isPregnant = true
        let ramipril = Intake(profileID: robin.id, name: "Ramipril", kind: .medicine, start: today.addingTimeInterval(-86_400 * 90))
        let advice = IntakeAdvice.list([], profile: expecting, intakes: [ramipril], today: today)
        XCTAssertTrue(advice.contains { $0.id == "caution_pregnant_ace" })
        XCTAssertTrue(advice.allSatisfy { $0.verdict == .caution })
        // Never for a man, whatever was saved.
        var man = person(.male)
        man.isPregnant = true
        XCTAssertFalse(IntakeAdvice.list([], profile: man, intakes: [ramipril], today: today).contains { $0.id.contains("pregnant") })
    }

    func testIllnesses() throws {
        var robin = person()
        robin.diet = .vegan
        let iron = Intake(profileID: robin.id, name: "Iron", start: today.addingTimeInterval(-86_400 * 90))
        XCTAssertFalse(IntakeAdvice.list([], profile: robin, intakes: [iron], today: today).contains { $0.id == "caution_hemochromatosis" })
        XCTAssertFalse(PersonalFactor.of(["ldl"], status: .normal, profile: robin, age: 38).contains { $0.id == "known_ldl" })
        robin.conditions = [.hemochromatosis, .heart, .hypothyroid]
        let advice = IntakeAdvice.list([], profile: robin, intakes: [iron], today: today)
        XCTAssertTrue(advice.contains { $0.id == "caution_hemochromatosis" })
        // Nothing the illness speaks against is suggested.
        XCTAssertFalse(advice.contains { $0.id == "iron" || $0.id == "iodine" })
        XCTAssertTrue(PersonalFactor.of(["ldl"], status: .normal, profile: robin, age: 38).contains { $0.id == "known_ldl" })
    }

    func testBodyValues() {
        var robin = person()
        func note(_ kind: BodyValue.Kind, _ value: Double, _ second: Double? = nil) -> BodyNote? {
            BodyNote.of(BodyValue(profileID: robin.id, kind: kind, date: today, value: value, second: second), profile: robin)
        }
        XCTAssertEqual(note(.bloodPressure, 122, 78)?.level, .fine)
        XCTAssertEqual(note(.bloodPressure, 136, 80)?.level, .look)
        XCTAssertEqual(note(.bloodPressure, 150, 121)?.level, .urgent)
        XCTAssertNil(note(.weight, 70))
        robin.heightCm = 170
        XCTAssertEqual(note(.weight, 70)?.level, .fine) // BMI 24.2
        XCTAssertEqual(note(.waist, 84)?.level, .fine)
        XCTAssertEqual(note(.waist, 86)?.level, .look)
        robin.backgrounds = [.southAsian]
        XCTAssertEqual(note(.weight, 70)?.level, .look)
        robin.isPregnant = true
        XCTAssertNil(note(.weight, 70))
        XCTAssertEqual(note(.bloodPressure, 142, 80)?.level, .urgent)
        XCTAssertFalse(BodyValue(profileID: robin.id, kind: .bloodPressure, date: today, value: 80, second: 120).isValid)
    }

    func testTickingOff() {
        var intake = Intake(profileID: UUID(), name: "Vitamin B12", start: Date.now.addingTimeInterval(-5 * 86_400).asDay)
        intake.setTaken(true, on: .now)
        intake.setTaken(true, on: .now.addingTimeInterval(-86_400))
        XCTAssertTrue(intake.wasTaken(on: .now))
        XCTAssertEqual(intake.takenCount(days: 14).taken, 2)
        XCTAssertEqual(intake.takenCount(days: 14).of, 6)
        intake.setTaken(false, on: .now)
        XCTAssertFalse(intake.wasTaken(on: .now))
    }

    func testSpreadsheetFieldsAreSafe() {
        XCTAssertEqual(CSVExport.field("=1+1", separator: ";"), "'=1+1")
        XCTAssertEqual(CSVExport.field("Lab; \"North\"", separator: ";"), "\"Lab; \"\"North\"\"\"")
        XCTAssertEqual(CSVExport.field("Ferritin", separator: ","), "Ferritin")
    }

    @MainActor
    func testOwnMarkersAndTable() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = Store(url: url)
        store.save(person())
        var custom = CustomMarker(name: "Taurine", unit: "mg/L", range: ValueRange(low: 5, high: 20))
        XCTAssertTrue(store.save(custom))
        store.save(BloodTest(profileID: store.data.profiles[0].id, date: today, country: .germany,
                             results: [LabResult(markerID: custom.id, value: 12.5, unit: "mg/L"), LabResult(markerID: "ferritin", value: 40, unit: "µg/L")]))
        custom.unit = "µmol/L"
        XCTAssertTrue(store.save(custom))
        XCTAssertEqual(store.data.customMarkers.count, 1)
        XCTAssertEqual(store.data.tests[0].results[0].unit, "µmol/L")
        let german = CSVExport.text(profile: store.data.profiles[0], store: store, locale: Locale(identifier: "de_DE"))
        XCTAssertTrue(german.contains(";Taurine;;12,5;µmol/L;"), german)
        let british = CSVExport.text(profile: store.data.profiles[0], store: store, locale: Locale(identifier: "en_GB"))
        XCTAssertTrue(british.contains(",Taurine,,12.5,µmol/L,"), british)
        store.delete(custom)
        XCTAssertEqual(store.data.tests[0].results.map(\.markerID), ["ferritin"])
    }
}

final class AdviceFitTests: XCTestCase {
    private func person(_ conditions: [Condition] = [], diet: Diet = .vegan) -> Profile {
        var person = Profile(name: "A", sex: .male, birthDate: Calendar.current.date(byAdding: .year, value: -40, to: .now) ?? .now)
        person.diet = diet
        person.conditions = conditions
        return person
    }

    private func point(_ id: String, _ value: Double, _ profile: Profile, fasting: Bool = true) throws -> HistoryPoint {
        let marker = try XCTUnwrap(Catalog.byID[id], id)
        let result = LabResult(markerID: id, value: value, unit: marker.baseUnit.symbol)
        var test = BloodTest(profileID: profile.id, date: .now, country: .germany, results: [result])
        test.fasting = fasting
        return HistoryPoint(test: test, result: result, marker: marker,
                            evaluation: .of(result, marker: marker, profile: profile, date: .now, isFasting: fasting))
    }

    func testSugarLimitsNeedAFastingTest() throws {
        let me = person()
        XCTAssertEqual(try point("glucose", 130, me).evaluation.status, .high)
        XCTAssertNotNil(SugarBand.of(try point("glucose", 130, me)))
        XCTAssertEqual(try point("glucose", 130, me, fasting: false).evaluation.status, .normal)
        XCTAssertNil(SugarBand.of(try point("glucose", 130, me, fasting: false)))
        let after = try [point("glucose", 130, me, fasting: false), point("triglycerides", 160, me, fasting: false), point("hdl", 35, me)]
        XCTAssertFalse(try XCTUnwrap(Overview.of(after, profile: me)).patterns.contains { $0.id == "pattern-metabolic" })
    }

    func testKnownDiabetesHasNoPrediabetes() throws {
        let me = person([.diabetes2])
        XCTAssertNil(SugarBand.of(try point("hba1c", 6.0, me)))
        let both = try [point("hba1c", 6.0, me), point("glucose", 110, me)]
        XCTAssertFalse(try XCTUnwrap(Overview.of(both, profile: me)).patterns.contains { $0.id == "pattern-sugar" })
    }

    func testIronOverloadGetsNoIronTips() throws {
        let me = person([.hemochromatosis])
        let low = Assessment.of(try point("ferritin", 12, me), previous: nil, profile: me)
        XCTAssertEqual(low.steps, [Advice.ironOverloadStep])
        XCTAssertNil(low.dietNote)
        let overview = try XCTUnwrap(Overview.of([point("ferritin", 12, me), point("hemoglobin", 11, me)], profile: me))
        XCTAssertFalse(overview.diet.contains { $0.id == "iron" })
        XCTAssertFalse(overview.patterns.flatMap(\.steps).contains { $0.contains("lentils") })
    }

    func testIodineAndSpironolactone() throws {
        let me = person()
        let dose = DoseSuggestion.of("iodine", profile: me, latest: [try point("tpo", 200, me)], intakes: [])
        XCTAssertNil(dose?.dose)
        let taken = [Intake(profileID: me.id, name: "Spironolactone", start: .now)]
        XCTAssertTrue(IntakeAdvice.list([try point("potassium", 5.6, me)], profile: me, intakes: taken).contains { $0.id == "caution_potassium_high" })
    }
}

final class DoseTests: XCTestCase {
    private func profile(_ sex: Sex = .male, age: Int = 30, diet: Diet = .vegan) -> Profile {
        var profile = Profile(name: "A", sex: sex, birthDate: Calendar.current.date(byAdding: .year, value: -age, to: .now) ?? .now)
        profile.diet = diet
        return profile
    }

    private func suggest(_ id: String, _ profile: Profile) -> DoseSuggestion? {
        DoseSuggestion.of(id, profile: profile, latest: [], intakes: [])
    }

    func testDoseTextGoesBothWays() {
        XCTAssertEqual(Dose("1000 µg daily"), Dose(amount: "1000", unit: .microgram))
        XCTAssertEqual(Dose("2,5 mg jeden zweiten Tag"), Dose(amount: "2,5", unit: .milligram, every: .otherDay))
        XCTAssertEqual(Dose("2000 IE einmal pro Woche"), Dose(amount: "2000", unit: .iu, every: .weekly))
        XCTAssertEqual(Dose("20 mg"), Dose(amount: "20", unit: .milligram))
        XCTAssertNil(Dose("1 in the morning, 2 at night"))
        XCTAssertNil(Dose("50 mg before breakfast"))
        for unit in Dose.Unit.allCases {
            let one = Dose(amount: "1", unit: unit)
            XCTAssertEqual(Dose(one.text), one, one.text)
        }
        for unit in Dose.Unit.allCases {
            for every in Dose.Every.allCases {
                let dose = Dose(amount: "5", unit: unit, every: every)
                XCTAssertEqual(Dose(dose.text), dose, dose.text)
            }
        }
    }

    func testSuggestionsFitThePerson() {
        XCTAssertEqual(suggest("b12", profile())?.dose, Dose(amount: "10", unit: .microgram))
        XCTAssertNil(suggest("b12", profile(diet: .none))?.dose)
        XCTAssertNil(suggest("iron", profile())?.dose)
        XCTAssertEqual(suggest("folic_acid", profile(.female))?.dose?.amount, "400")
        XCTAssertNil(suggest("folic_acid", profile(.male))?.dose)
        XCTAssertEqual(suggest("vitamin_d", profile(age: 70))?.dose?.amount, "20")
        XCTAssertNil(suggest("b12", profile(age: 12))?.dose)
        XCTAssertNil(suggest("thyroxine", profile()))
        XCTAssertEqual(suggest("vitamin_d", profile())?.usesResults, false)
        XCTAssertEqual(suggest("iodine", profile())?.dose?.amount, "100")
        XCTAssertEqual(suggest("selenium", profile())?.dose?.amount, "45")
    }
}

final class GermanTests: XCTestCase {
    /// The same line in both languages, for every line of the app's text files.
    private func pairs(_ file: String) throws -> [(english: String, german: String)] {
        let english = Catalog.english(file)
        return Array(zip(english, try XCTUnwrap(Translation.german[file]).applied(to: english)))
    }

    func testEveryLineIsTranslatedAndReadable() throws {
        for file in Translation.german.keys {
            for (english, german) in try pairs(file) {
                XCTAssertNotEqual(english, german, "\(file): \(english.prefix(40))")
                let pieces = german.components(separatedBy: "[").dropFirst()
                for piece in pieces {
                    let tags = piece.prefix { $0 != ":" }.split(separator: ",").map(String.init)
                    XCTAssertTrue(Set(tags).isSubset(of: Audience.allTags), "\(file): \(piece.prefix(30))")
                    XCTAssertTrue(piece.contains("]"), "\(file): \(piece.prefix(30))")
                }
            }
        }
        for (english, german) in try pairs("markers") {
            let one = try XCTUnwrap(Catalog.parseLine(english)), other = try XCTUnwrap(Catalog.parseLine(german))
            XCTAssertEqual(one.units, other.units)
            XCTAssertEqual(one.rules, other.rules)
            XCTAssertTrue(other.aliases.contains(one.name))
        }
        for (english, german) in try pairs("intakes") {
            XCTAssertEqual(Substance.parseLine(english)?.markerIDs, try XCTUnwrap(Substance.parseLine(german)).markerIDs)
        }
        for (_, german) in try pairs("advice") { XCTAssertNotNil(Advice.parseLine(german), String(german.prefix(40))) }
        for (_, german) in try pairs("factors") { XCTAssertNotNil(PersonalFactor.parseLine(german), String(german.prefix(40))) }
    }

    /// Reports have to be read the same way when the phone is set to German.
    func testReportsAreReadWithGermanNames() throws {
        let markers = try pairs("markers").compactMap { Catalog.parseLine($0.german) }
        XCTAssertEqual(markers.count, Catalog.markers.count)
        for (text, id) in [("Hämoglobin 14,8 g/dl 13,5 - 17,5", "hemoglobin"), ("Ferritin 88 ng/ml 30 - 400", "ferritin"), ("Potassium 4.2 mmol/L 3.5 - 5.1", "potassium")] {
            let found = LabParser.parse([ScannedLine(text: text)], country: .germany, markers: markers)
            XCTAssertEqual(found.first?.markerID, id, text)
        }
    }

    func testAppTextsAreThere() throws {
        let path = try XCTUnwrap(Bundle.main.path(forResource: "de", ofType: "lproj"))
        let german = try XCTUnwrap(Bundle(path: path))
        XCTAssertEqual(german.localizedString(forKey: "Settings", value: nil, table: nil), "Einstellungen")
        XCTAssertEqual(german.localizedString(forKey: "Harder to get on your diet", value: nil, table: nil), "Bei deiner Ernährung schwerer zu bekommen")
    }
}

final class ChangesTests: XCTestCase {
    @MainActor
    func testWhatMovedSinceTheLastTest() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = Store(url: url)
        store.save(Profile(name: "Alex", sex: .male, birthDate: Date(timeIntervalSince1970: 0)))
        let person = store.data.profiles[0]
        func add(_ values: [(String, Double)], daysAgo: Double) {
            store.save(BloodTest(profileID: person.id, date: .now.addingTimeInterval(-daysAgo * 86_400), country: .germany,
                                 results: values.map { LabResult(markerID: $0.0, value: $0.1, unit: Catalog.byID[$0.0]!.baseUnit.symbol) }))
        }
        XCTAssertNil(Changes.of(person, store: store))
        add([("ferritin", 10), ("potassium", 4.2), ("sodium", 140)], daysAgo: 100)
        XCTAssertNil(Changes.of(person, store: store))
        add([("ferritin", 90), ("potassium", 5.9), ("sodium", 141), ("tsh", 2)], daysAgo: 5)
        let changes = try XCTUnwrap(Changes.of(person, store: store))
        XCTAssertEqual(changes.newlyOutside.map(\.point.marker.id), ["potassium"])
        XCTAssertEqual(changes.backInRange.map(\.point.marker.id), ["ferritin"])
        XCTAssertEqual(changes.compared, 3)
    }

    func testDiscussedNotesComeBack() {
        var person = Profile(name: "Alex", sex: .male, birthDate: Date(timeIntervalSince1970: 0))
        person.setDiscussed("a", true)
        XCTAssertTrue(person.hasDiscussed("a"))
        XCTAssertFalse(person.hasDiscussed("b"))
        XCTAssertFalse(person.hasDiscussed("a", today: Date.now.addingTimeInterval(400 * 86_400)))
        person.setDiscussed("a", false)
        XCTAssertNil(person.discussed)
    }
}

final class PeopleTests: XCTestCase {
    @MainActor
    func testTestsStayWithTheirPerson() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = Store(url: url)
        let first = Profile(name: "Alex", sex: .male, birthDate: Date(timeIntervalSince1970: 0)), second = Profile(name: "Sam", sex: .female, birthDate: Date(timeIntervalSince1970: 0))
        store.save(first)
        store.save(second)
        var test = BloodTest(profileID: first.id, date: .now, country: .germany,
                             results: ["ferritin", "tsh", "ldl", "hdl", "potassium"].map { LabResult(markerID: $0, value: 3, unit: Catalog.byID[$0]!.baseUnit.symbol) })
        store.save(test)
        store.select(try XCTUnwrap(store.data.profiles.last))
        XCTAssertEqual(store.owner(of: store.data.tests[0])?.name, "Alex")

        // The same report again, also with another date, but not for another person.
        test.id = UUID()
        XCTAssertNotNil(store.duplicate(of: test))
        test.date = Date.now.addingTimeInterval(-40 * 86_400)
        XCTAssertNotNil(store.duplicate(of: test))
        test.profileID = second.id
        XCTAssertNil(store.duplicate(of: test))
    }

    @MainActor
    func testRememberedResultsFollowEveryChange() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = Store(url: url)
        store.save(Profile(name: "Alex", sex: .male, birthDate: Date(timeIntervalSince1970: 0)))
        store.save(BloodTest(profileID: store.data.profiles[0].id, date: .now, country: .germany, results: [LabResult(markerID: "ferritin", value: 50, unit: "µg/L")]))
        XCTAssertEqual(store.latest(for: store.data.profiles[0]).first?.evaluation.status, .normal)
        var person = store.data.profiles[0]
        person.ranges["ferritin"] = ValueRange(low: 60)
        store.save(person)
        XCTAssertEqual(store.latest(for: store.data.profiles[0]).first?.evaluation.status, .low)
        var test = store.data.tests[0]
        test.results[0].value = 70
        store.save(test)
        XCTAssertEqual(store.latest(for: store.data.profiles[0]).first?.evaluation.value, 70)
        store.delete(store.data.tests[0])
        XCTAssertTrue(store.latest(for: store.data.profiles[0]).isEmpty)
    }
}

final class StorageTests: XCTestCase {
    private var url: URL!

    override func setUp() { url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).json") }
    override func tearDown() { try? FileManager.default.removeItem(at: url) }

    @MainActor
    func testDataSurvivesARestart() {
        let profile = Profile(name: "Alex", sex: .male, birthDate: .distantPast)
        let store = Store(url: url)
        store.save(profile)
        store.save(BloodTest(profileID: profile.id, date: .now, country: .uk, results: [LabResult(markerID: "ldl", value: 3.6, unit: "mmol/L")]))
        let reopened = Store(url: url)
        XCTAssertNil(reopened.loadError)
        XCTAssertEqual(reopened.data, store.data)
        XCTAssertEqual(reopened.latest(for: profile).count, 1)
    }

    @MainActor
    func testUnreadableDataIsNeverOverwritten() throws {
        let damaged = Data("not json".utf8)
        try damaged.write(to: url)
        let store = Store(url: url)
        XCTAssertNotNil(store.loadError)
        XCTAssertFalse(store.update { $0.profiles = [] })
        XCTAssertEqual(try Data(contentsOf: url), damaged)
    }

    func testBackupRoundTrip() throws {
        var data = AppData()
        data.profiles = [Profile(name: "Alex", sex: .male, birthDate: Date(timeIntervalSince1970: 0))]
        let file = try Backup.encrypt(data, password: "correct horse", iterations: 1000)
        XCTAssertNil(file.range(of: Data("Alex".utf8)))
        XCTAssertEqual(try Backup.decrypt(file, password: "correct horse"), data)
        XCTAssertThrowsError(try Backup.decrypt(file, password: "wrong"))
        XCTAssertThrowsError(try Backup.decrypt(Data("junk".utf8), password: "correct horse"))
    }
}
