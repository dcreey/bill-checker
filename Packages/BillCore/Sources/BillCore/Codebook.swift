import Foundation

// Plain-language code explanations limited to legally publishable text (docs/code-licensing.md): no AMA CPT, ADA CDT or NUBC wording.
public final class Codebook: Sendable {
    public static let shared = Codebook()

    struct File: Decodable, Sendable {
        struct H: Decodable, Sendable { let l, s: String; let t: String? }
        let hcpcs: [String: H]
        let cpt_labels: [String: String]
        let rbcs_names: [String]
        let rbcs: [String: [Int]]
        let hcpcs_source: String
    }

    let file: File?

    public init(bundle: Bundle? = nil) {
        file = (bundle ?? .module).url(forResource: "codebook", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(File.self, from: $0) }
    }

    public struct Explanation: Hashable, Sendable {
        public var text: String
        public var source: Source
        public var typeOfService, terminated: String?
    }

    public enum Source: String, Hashable, Sendable { case cmsHCPCS, labLabel, cmsRBCS, section, dental, unknown }

    public func explain(_ code: BillingCode, lang: Lang = .en) -> Explanation {
        let rbcs = typeOfService(code.code)
        switch code.type {
        case .hcpcs:
            if code.code.hasPrefix("D") { return Explanation(text: L10n.t(.dentalCode, lang), source: .dental) }
            if let h = file?.hcpcs[code.code] { return Explanation(text: h.l.isEmpty ? h.s : h.l, source: .cmsHCPCS, typeOfService: rbcs, terminated: h.t) }
            return Explanation(text: L10n.t(.unknownCode, lang), source: .unknown, typeOfService: rbcs)
        case .cpt:
            if let label = file?.cpt_labels[code.code] { return Explanation(text: label, source: .labLabel, typeOfService: rbcs) }
            if let rbcs { return Explanation(text: rbcs.components(separatedBy: " > ").last ?? rbcs, source: .cmsRBCS, typeOfService: rbcs) }
            return Explanation(text: CPTSections.describe(code.code, lang: lang), source: .section)
        }
    }

    public func typeOfService(_ code: String) -> String? {
        guard let f = file, let trip = f.rbcs[code] else { return nil }
        let parts = trip.compactMap { (0..<f.rbcs_names.count).contains($0) ? f.rbcs_names[$0].nonEmpty : nil }
        return parts.isEmpty ? nil : parts.joined(separator: " > ")
    }

    public func hcpcsUnit(_ code: String) -> String? {
        guard let l = file?.hcpcs[code]?.l.lowercased(),
              let r = l.range(of: #"(per |, )\d[\d.,]* ?(mg|mcg|ml|cc|units?|gm|g|iu)\b.*$"#, options: .regularExpression) else { return nil }
        return String(l[r]).trimmingCharacters(in: CharacterSet(charactersIn: ", "))
    }

    public var hcpcsSource: String { file?.hcpcs_source ?? "" }
    public var isLoaded: Bool { file != nil }
}

private func lookupRange(_ code: String, in table: [(ClosedRange<Int>, String, String)], _ lang: Lang) -> String? {
    Int(code).flatMap { n in table.first { $0.0.contains(n) } }.map { lang == .es ? $0.2 : $0.1 }
}

public enum CPTSections {
    static let suffixes: [Character: (String, String)] = [
        "F": ("Quality-tracking code (usually no charge)", "Código de seguimiento de calidad (normalmente sin cargo)"),
        "T": ("Code for a new or emerging technology", "Código de tecnología nueva o experimental"),
        "U": ("Proprietary lab test", "Análisis de laboratorio propietario"),
        "A": ("Vaccine given", "Aplicación de vacuna"),
        "M": ("Multi-test analysis with an algorithm", "Análisis con algoritmo de varias pruebas")
    ]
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
        if code.count == 5, let last = code.last, let pair = suffixes[last] { return lang == .es ? pair.1 : pair.0 }
        return lookupRange(code, in: table, lang) ?? (lang == .es ? "Código de procedimiento" : "Procedure code")
    }
}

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

    public static func describe(_ code: String, lang: Lang = .en) -> String? { lookupRange(code, in: groups, lang) }
}
