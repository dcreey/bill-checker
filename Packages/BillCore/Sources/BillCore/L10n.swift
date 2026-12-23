import Foundation

public enum Lang: String, CaseIterable, Sendable, Codable {
    case en, es
    public static var device: Lang { Locale.preferredLanguages.first?.hasPrefix("es") == true ? .es : .en }
    public var locale: Locale { Locale(identifier: self == .es ? "es_US" : "en_US") }
}

/// Every sentence the checks and letters produce, in English and Spanish. Kept in code (not a strings file) so the
/// tests can check both languages on any platform. Spanish wording needs a native speaker's review (REPORT.md).
public enum L10n {
    public enum Key: String, CaseIterable {
        case dentalCode, unknownCode
        case dupTitle, dupDetail, sameDayTitle, sameDayDetail, unitMathTitle, unitMathDetail, totalTitle, totalDetail, balanceTitle, balanceDetail
        case unbundleTitle, unbundleDetail, twoEDTitle, twoEDDetail, drawsTitle, drawsDetail, level5Title, level5Detail
        case convenienceTitle, convenienceDetail, vagueTitle, vagueDetail, terminatedTitle, terminatedDetail
        case noCodesTitle, noCodesDetail, gfeTitle, gfeDetail, nsaTitle, nsaDetail, nsaEmergencyDetail
        case eobMathTitle, eobMathDetail, eobShareTitle, eobShareDetail, billAboveEOBTitle, billAboveEOBDetail
        case aboveListTitle, aboveListDetail, aboveAreaTitle, aboveAreaDetail, cashTitle, cashDetail
    }

    static let table: [Key: (en: String, es: String)] = [
        .dentalCode: ("Dental code (its official description is the American Dental Association's and isn't shown)",
                      "Código dental (su descripción oficial pertenece a la Asociación Dental Americana y no se muestra)"),
        .unknownCode: ("Code not found in the public code lists", "Código no encontrado en las listas públicas de códigos"),

        .dupTitle: ("Possible duplicate charge", "Posible cargo duplicado"),
        .dupDetail: ("\"%@\" for %@ appears more than once, with the same date, units and price. Some services really are repeated (a second dose, a repeat test), so ask the provider to confirm both happened, or remove one.",
                     "\"%@\" por %@ aparece más de una vez, con la misma fecha, unidades y precio. Algunos servicios sí se repiten (una segunda dosis, una prueba repetida), así que pida que confirmen que ambos ocurrieron o que eliminen uno."),
        .sameDayTitle: ("Code %@ billed more than once on the same day", "Código %@ cobrado más de una vez el mismo día"),
        .sameDayDetail: ("Code %@ appears %d times on the same day with different units or prices. That can be right, but it's worth asking what each line is for.",
                         "El código %@ aparece %d veces el mismo día con diferentes unidades o precios. Puede ser correcto, pero vale la pena preguntar para qué es cada línea."),
        .unitMathTitle: ("Units times price doesn't match the line total", "Las unidades por el precio no coinciden con el total de la línea"),
        .unitMathDetail: ("\"%@\": %@ × %@ = %@, but the line says %@.", "\"%@\": %@ × %@ = %@, pero la línea dice %@."),
        .totalTitle: ("The lines don't add up to the total", "Las líneas no suman el total"),
        .totalDetail: ("The charges we read add up to %@, but the bill's total is %@. Check that every line was read (see \"Rows not read\"); if they were, ask the provider to explain the difference.",
                       "Los cargos que leímos suman %@, pero el total de la factura es %@. Revise que se hayan leído todas las líneas (vea \"Filas no leídas\"); si es así, pida que le expliquen la diferencia."),
        .balanceTitle: ("The balance doesn't match the payments", "El saldo no coincide con los pagos"),
        .balanceDetail: ("Total %@ − insurance %@ − adjustments %@ − your payments %@ = %@, but the bill asks for %@.",
                         "Total %@ − seguro %@ − ajustes %@ − sus pagos %@ = %@, pero la factura pide %@."),
        .unbundleTitle: ("A test may be billed twice (panel and its parts)", "Una prueba podría cobrarse dos veces (el panel y sus partes)"),
        .unbundleDetail: ("Code %@ is a group of tests that usually already includes %@, billed separately on the same day. Ask whether these were separate tests or should be part of the panel.",
                          "El código %@ es un grupo de pruebas que normalmente ya incluye %@, cobrado por separado el mismo día. Pregunte si fueron pruebas aparte o si deberían ser parte del panel."),
        .twoEDTitle: ("Two emergency visit levels on the same day", "Dos niveles de visita de emergencia el mismo día"),
        .twoEDDetail: ("An emergency room visit is usually billed once per visit, at one level. Ask why there are two.",
                       "Una visita a la sala de emergencias normalmente se cobra una vez por visita, en un solo nivel. Pregunte por qué hay dos."),
        .drawsTitle: ("Several blood draws in one day", "Varias extracciones de sangre en un día"),
        .drawsDetail: ("Blood draw billed %@ times. Many insurers pay for one draw per day however many tubes are taken; ask if each was a separate draw.",
                       "Extracción de sangre cobrada %@ veces. Muchos seguros pagan una extracción por día sin importar cuántos tubos se tomen; pregunte si cada una fue aparte."),
        .level5Title: ("Highest level of emergency visit", "Nivel más alto de visita de emergencia"),
        .level5Detail: ("Level 5 is for the most serious visits. It's often right, but it's the level billing advocates most often question. If your visit was simple, you can ask for the record that supports it.",
                        "El nivel 5 es para las visitas más graves. A menudo es correcto, pero es el nivel que los defensores de pacientes cuestionan con más frecuencia. Si su visita fue sencilla, puede pedir el expediente que lo justifica."),
        .convenienceTitle: ("Personal convenience item", "Artículo de conveniencia personal"),
        .convenienceDetail: ("\"%@\" is in the personal-convenience group (things like a TV or a comfort kit), which insurance usually doesn't cover. Ask whether you agreed to it.",
                             "\"%@\" está en el grupo de conveniencia personal (como televisión o un kit de comodidad), que el seguro normalmente no cubre. Pregunte si usted lo aceptó."),
        .vagueTitle: ("Vague charge: ask what it is", "Cargo poco claro: pregunte qué es"),
        .vagueDetail: ("\"%@\" doesn't say what it was. You can ask for the specific items. (Some states, like Florida, don't allow \"miscellaneous\" charges on itemized bills.)",
                       "\"%@\" no dice qué fue. Puede pedir los artículos específicos. (Algunos estados, como Florida, no permiten cargos \"misceláneos\" en las facturas detalladas.)"),
        .terminatedTitle: ("Code %@ was retired", "El código %@ fue retirado"),
        .terminatedDetail: ("CMS ended code %@ in %@, before this date of service. Ask the provider to check the code.",
                            "CMS dio de baja el código %@ en %@, antes de esta fecha de servicio. Pida al proveedor que revise el código."),
        .noCodesTitle: ("This is a summary bill: ask for the itemized one", "Esta es una factura resumida: pida la detallada"),
        .noCodesDetail: ("The bill shows totals by department but no billing codes, so it can't be checked line by line. Ask for an itemized bill with codes, dates and units (the app writes the request), then scan that.",
                         "La factura muestra totales por departamento pero no códigos, así que no se puede revisar línea por línea. Pida una factura detallada con códigos, fechas y unidades (la app escribe la solicitud) y escanéela."),
        .gfeTitle: ("Bill is $400 or more over your good-faith estimate", "La factura supera en $400 o más su estimado de buena fe"),
        .gfeDetail: ("The bill (%1$@) is %3$@ more than your good-faith estimate (%2$@). If you paid without insurance, you can start the federal patient-provider dispute process within 120 days of the bill's date (cms.gov/medical-bill-rights). The provider can't send the bill to collections while it's under dispute.",
                     "La factura (%1$@) supera en %3$@ su estimado de buena fe (%2$@). Si pagó sin seguro, puede iniciar el proceso federal de disputa entre paciente y proveedor dentro de 120 días desde la fecha de la factura (cms.gov/medical-bill-rights). El proveedor no puede enviar la factura a cobranza mientras esté en disputa."),
        .nsaTitle: ("Out-of-network: check your No Surprises Act protections", "Fuera de la red: revise sus protecciones de la Ley Sin Sorpresas"),
        .nsaDetail: ("This care was out-of-network. If it was at an in-network hospital or surgery center (an out-of-network doctor there, like an anesthesiologist or radiologist), federal law generally limits you to your in-network share unless you signed a notice-and-consent form beforehand. Complaints: cms.gov/nosurprises or 1-800-985-3059.",
                     "Esta atención fue fuera de la red. Si fue en un hospital o centro quirúrgico dentro de la red (con un médico fuera de la red, como un anestesiólogo o radiólogo), la ley federal generalmente limita su pago a lo que pagaría dentro de la red, salvo que haya firmado antes un formulario de aviso y consentimiento. Quejas: cms.gov/nosurprises o 1-800-985-3059."),
        .nsaEmergencyDetail: ("Emergency care billed out-of-network. Under the No Surprises Act, for emergency care you generally owe only your in-network share (copay, coinsurance, deductible), and the provider can't bill you the rest. Ask your insurer to process it at in-network rates. Complaints: cms.gov/nosurprises or 1-800-985-3059.",
                              "Atención de emergencia cobrada fuera de la red. Según la Ley Sin Sorpresas, por atención de emergencia generalmente solo debe su parte dentro de la red (copago, coseguro, deducible) y el proveedor no puede cobrarle el resto. Pida a su seguro que la procese con tarifas dentro de la red. Quejas: cms.gov/nosurprises o 1-800-985-3059."),
        .eobMathTitle: ("EOB math doesn't add up", "Los cálculos de la explicación de beneficios no cuadran"),
        .eobMathDetail: ("\"%@\": allowed %@ minus plan paid %@ doesn't equal what it says you owe (%@). Ask your insurer to explain.",
                         "\"%@\": lo permitido %@ menos lo pagado por el plan %@ no es igual a lo que dice que usted debe (%@). Pida a su seguro una explicación."),
        .eobShareTitle: ("You're asked for more than your cost sharing", "Le piden más que su parte del costo"),
        .eobShareDetail: ("\"%@\": you owe %@, but deductible, copay, coinsurance and non-covered amounts add up to %@.",
                          "\"%@\": usted debe %@, pero el deducible, copago, coseguro y montos no cubiertos suman %@."),
        .billAboveEOBTitle: ("The bill asks for more than your insurer says you owe", "La factura pide más de lo que su seguro dice que debe"),
        .billAboveEOBDetail: ("The bill's balance is %@, but the explanation of benefits says you owe %@. An in-network provider generally can't bill you more than the EOB says. Ask the provider to correct it before you pay.",
                              "El saldo de la factura es %@, pero la explicación de beneficios dice que usted debe %@. Un proveedor dentro de la red generalmente no puede cobrarle más de lo que dice la explicación. Pida que lo corrijan antes de pagar."),
        .aboveListTitle: ("Charged more than the hospital's own published price", "Cobrado más que el precio publicado por el propio hospital"),
        .aboveListDetail: ("Code %@ is billed at %@ per unit. %@ publishes a list price of at most %@ for it (price file dated %@, via Medical Cost Map). Hospitals must publish their standard charges; ask them to explain or correct the difference.",
                           "El código %@ se cobra a %@ por unidad. %@ publica un precio de lista de hasta %@ (archivo de precios con fecha %@, vía Medical Cost Map). Los hospitales deben publicar sus cargos estándar; pida que expliquen o corrijan la diferencia."),
        .aboveAreaTitle: ("Higher than every nearby hospital's list price", "Más alto que el precio de lista de todos los hospitales cercanos"),
        .aboveAreaDetail: ("Code %@ is billed at %@ per unit, above the list price of all %d nearby hospitals in Medical Cost Map (highest: %@). This hospital's own prices aren't in the data, so this is a comparison, not proof of a mistake.",
                           "El código %@ se cobra a %@ por unidad, más que el precio de lista de los %d hospitales cercanos en Medical Cost Map (el más alto: %@). Los precios de este hospital no están en los datos, así que es una comparación, no prueba de un error."),
        .cashTitle: ("The hospital publishes a lower cash price", "El hospital publica un precio en efectivo más bajo"),
        .cashDetail: ("For code %@ the hospital's published cash price is %@, less than the %@ billed. If you're paying yourself, ask to be charged the cash price.",
                      "Para el código %@ el precio en efectivo publicado por el hospital es %@, menos que los %@ cobrados. Si paga usted mismo, pida que le cobren el precio en efectivo.")
    ]

    public static func t(_ key: Key, _ lang: Lang) -> String {
        guard let e = table[key] else { return key.rawValue }
        return lang == .es ? e.es : e.en
    }

    public static func f(_ key: Key, _ lang: Lang, _ args: CVarArg...) -> String {
        String(format: t(key, lang), locale: lang.locale, arguments: args)
    }
}
