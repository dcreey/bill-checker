import Foundation

/// Plain-language explanations of billing codes, limited to what may legally be shown (see docs/code-licensing.md):
/// - HCPCS Level II: CMS's own descriptions (public domain), dental D codes excluded (ADA copyright).
/// - CPT: never the AMA's descriptions. Our own label where the lab has written one, else CMS's type-of-service
///   classification (RBCS), else the section of the code set, in our own words.
/// - Revenue codes: our own words for each group; the official NUBC wording is the AHA's.
public final class Codebook: @unchecked Sendable {
    public static let shared = Codebook()

    struct File: Decodable {
        struct H: Decodable { let l: String; let s: String; let t: String? }
        let hcpcs: [String: H]
        let cpt_labels: [String: String]
        let rbcs_names: [String]
        let rbcs: [String: [Int]]
        let hcpcs_source: String
    }

    let file: File?

    public convenience init() { self.init(bundle: nil) }

    public init(bundle: Bundle?) {
        let bundle = bundle ?? Bundle.module
        if let url = bundle.url(forResource: "codebook", withExtension: "json"), let data = try? Data(contentsOf: url) {
            file = try? JSONDecoder().decode(File.self, from: data)
        } else {
            file = nil
        }
    }

    public struct Explanation: Hashable, Sendable {
        /// The main words to show.
        public var text: String
        /// Where the words come from, shown under them.
        public var source: Source
        /// CMS's type-of-service classification, e.g. "Test > General Laboratory > Blood Count".
        public var typeOfService: String?
        /// HCPCS codes that CMS has ended.
        public var terminated: String?
    }

    public enum Source: String, Hashable, Sendable {
        case cmsHCPCS      // CMS HCPCS Level II file (public domain)
        case labLabel      // our own plain-language label (Useful AI Lab, MIT)
        case cmsRBCS       // CMS RBCS classification only
        case section       // our own description of the part of the code set
        case dental        // a D code: not explained (ADA copyright)
        case unknown
    }

    public func explain(_ code: BillingCode, lang: Lang = .en) -> Explanation {
        let rbcs = typeOfService(code.code)
        switch code.type {
        case .hcpcs:
            if code.code.hasPrefix("D") { return Explanation(text: L10n.t(.dentalCode, lang), source: .dental, typeOfService: nil) }
            if let h = file?.hcpcs[code.code] {
                return Explanation(text: h.l.isEmpty ? h.s : h.l, source: .cmsHCPCS, typeOfService: rbcs, terminated: h.t)
            }
            return Explanation(text: L10n.t(.unknownCode, lang), source: .unknown, typeOfService: rbcs)
        case .cpt:
            if let label = file?.cpt_labels[code.code] { return Explanation(text: label, source: .labLabel, typeOfService: rbcs) }
            if let rbcs { return Explanation(text: rbcs.components(separatedBy: " > ").last ?? rbcs, source: .cmsRBCS, typeOfService: rbcs) }
            return Explanation(text: CPTSections.describe(code.code, lang: lang), source: .section, typeOfService: nil)
        }
    }

    public func typeOfService(_ code: String) -> String? {
        guard let f = file, let trip = f.rbcs[code] else { return nil }
        let parts = trip.compactMap { $0 < f.rbcs_names.count ? f.rbcs_names[$0] : nil }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " > ")
    }

    /// The HCPCS unit in the description ("per 1 mg", "1000 cc"), used to explain why a drug line has many units.
    public func hcpcsUnit(_ code: String) -> String? {
        guard let l = file?.hcpcs[code]?.l.lowercased() else { return nil }
        if let r = l.range(of: #"(per |, )\d[\d.,]* ?(mg|mcg|ml|cc|units?|gm|g|iu)\b.*$"#, options: .regularExpression) {
            return String(l[r]).trimmingCharacters(in: CharacterSet(charactersIn: ", "))
        }
        return nil
    }

    public var hcpcsSource: String { file?.hcpcs_source ?? "" }
    public var isLoaded: Bool { file != nil }
}

/// The parts of the CPT code set, described in our own words. Section boundaries are facts about the numbering;
/// none of this is AMA text.
public enum CPTSections {
    static let table: [(ClosedRange<Int>, String, String)] = [
        (100...1999, "Anesthesia during a procedure", "Anestesia durante un procedimiento"),
        (10004...69990, "Surgery or another procedure", "Cirugía u otro procedimiento"),
        (70010...79999, "Imaging (X-ray, CT, MRI, ultrasound) or nuclear medicine", "Imágenes (rayos X, tomografía, resonancia, ultrasonido) o medicina nuclear"),
        (80047...89398, "Lab test", "Análisis de laboratorio"),
        (90281...99199, "Medical service, test or treatment (shots, heart and lung tests, therapy and others)", "Servicio médico, prueba o tratamiento (vacunas, pruebas del corazón y los pulmones, terapia y otros)"),
        (99202...99499, "Visit with a doctor or other clinician (office, hospital, emergency room)", "Consulta con un médico u otro profesional (consultorio, hospital, sala de emergencias)"),
        (99500...99607, "Home health or medication management service", "Servicio de salud en el hogar o manejo de medicamentos")
    ]

    public static func describe(_ code: String, lang: Lang) -> String {
        if code.count == 5, let last = code.last, !last.isNumber {
            switch last {
            case "F": return lang == .es ? "Código de seguimiento de calidad (normalmente sin cargo)" : "Quality-tracking code (usually no charge)"
            case "T": return lang == .es ? "Código de tecnología nueva o experimental" : "Code for a new or emerging technology"
            case "U": return lang == .es ? "Análisis de laboratorio propietario" : "Proprietary lab test"
            case "A": return lang == .es ? "Aplicación de vacuna" : "Vaccine given"
            case "M": return lang == .es ? "Análisis con algoritmo de varias pruebas" : "Multi-test analysis with an algorithm"
            default: break
            }
        }
        guard let n = Int(code) else { return lang == .es ? "Código de procedimiento" : "Procedure code" }
        for (range, en, es) in table where range.contains(n) { return lang == .es ? es : en }
        return lang == .es ? "Código de procedimiento" : "Procedure code"
    }
}

/// UB-04 revenue codes: which department of the hospital a charge comes from. Group names are our own plain words, not
/// the NUBC's official descriptions (copyrighted by the American Hospital Association).
public enum RevenueCodes {
    static let groups: [(ClosedRange<Int>, String, String)] = [
        (100...219, "Hospital room and board (a bed for the night)", "Habitación y comida en el hospital"),
        (220...229, "Special charges", "Cargos especiales"),
        (230...239, "Extra nursing charges", "Cargos adicionales de enfermería"),
        (240...249, "Extra ancillary charges", "Cargos auxiliares adicionales"),
        (250...259, "Pharmacy: medicines", "Farmacia: medicamentos"),
        (260...269, "IV therapy", "Terapia intravenosa"),
        (270...279, "Medical and surgical supplies", "Suministros médicos y quirúrgicos"),
        (280...289, "Cancer treatment", "Tratamiento del cáncer"),
        (290...299, "Medical equipment", "Equipo médico"),
        (300...319, "Laboratory and pathology", "Laboratorio y patología"),
        (320...329, "X-rays and other diagnostic imaging", "Rayos X y otras imágenes"),
        (330...339, "Radiation therapy and chemotherapy", "Radioterapia y quimioterapia"),
        (340...349, "Nuclear medicine", "Medicina nuclear"),
        (350...359, "CT scan", "Tomografía (TC)"),
        (360...369, "Operating room", "Quirófano"),
        (370...379, "Anesthesia", "Anestesia"),
        (380...399, "Blood and blood products", "Sangre y productos sanguíneos"),
        (400...409, "Other imaging (such as ultrasound or mammogram)", "Otras imágenes (como ultrasonido o mamografía)"),
        (410...419, "Breathing treatments", "Tratamientos respiratorios"),
        (420...449, "Physical, occupational or speech therapy", "Terapia física, ocupacional o del habla"),
        (450...459, "Emergency room", "Sala de emergencias"),
        (460...469, "Lung function tests", "Pruebas de función pulmonar"),
        (470...479, "Hearing tests", "Pruebas de audición"),
        (480...489, "Heart tests (cardiology)", "Pruebas del corazón (cardiología)"),
        (490...499, "Outpatient surgery", "Cirugía ambulatoria"),
        (500...519, "Clinic visit", "Consulta en clínica"),
        (520...529, "Clinic visit (free-standing or rural clinic)", "Consulta en clínica (independiente o rural)"),
        (610...619, "MRI", "Resonancia magnética"),
        (620...629, "Supplies (extension of medical/surgical supplies)", "Suministros (extensión de suministros médicos)"),
        (630...639, "Medicines (extension of pharmacy)", "Medicamentos (extensión de farmacia)"),
        (700...709, "Cast room", "Sala de yesos"),
        (710...719, "Recovery room", "Sala de recuperación"),
        (720...729, "Labor and delivery room", "Sala de parto"),
        (730...739, "Heart tracing (EKG/ECG)", "Electrocardiograma (ECG)"),
        (740...749, "Brain wave test (EEG)", "Electroencefalograma (EEG)"),
        (750...759, "Digestive tract procedures", "Procedimientos del aparato digestivo"),
        (760...769, "Treatment or observation room", "Sala de tratamiento u observación"),
        (790...799, "Kidney stone treatment", "Tratamiento de cálculos renales"),
        (800...809, "Dialysis (inpatient)", "Diálisis (hospitalizado)"),
        (810...819, "Organ acquisition", "Obtención de órganos"),
        (820...889, "Dialysis", "Diálisis"),
        (900...919, "Behavioral health", "Salud mental"),
        (920...929, "Other diagnostic services", "Otros servicios de diagnóstico"),
        (940...949, "Other therapeutic services", "Otros servicios terapéuticos"),
        (960...989, "Professional fees (a doctor's or clinician's own charge)", "Honorarios profesionales"),
        (990...999, "Patient convenience items (often not covered)", "Artículos de conveniencia (a menudo no cubiertos)")
    ]

    public static func describe(_ code: String, lang: Lang = .en) -> String? {
        guard let n = Int(code) else { return nil }
        for (range, en, es) in groups where range.contains(n) { return lang == .es ? es : en }
        return nil
    }
}
