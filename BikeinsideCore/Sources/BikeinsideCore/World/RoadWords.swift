import Foundation

/// Everything fans may have painted on the road. `{}` is the rider's first name in capitals;
/// a line with a name that doesn't fit across the road is left out for that rider.
public enum RoadWords {
    /// On the way up.
    static let climb = [
        "HEJA {}!", "KÄMPA {}!", "KOM IGEN {}", "STARKT {}!", "{} KAN!", "{} FLYGER", "{} ♥ BACKEN", "GO {} GO!", "ANDAS {}", "SÅ JA {}!",
        "UPP MED {}", "MERA {}!", "{} ÄR STARK", "{} {}!", "VI SER DIG {}", "OJ OJ {}!",
        "HEJA HEJA!", "KÄMPA!", "DU ÄR STARK", "ANDAS", "TRAMPA PÅ!", "ÄLSKA BACKEN", "BRA JOBBAT!", "HÅLL I!", "UPP UPP UPP", "♥♥♥",
        "SÅ JA!", "STARKA BEN", "ETT TRAMP TILL", "INTE STANNA NU", "LUGN OCH STARK", "BARA EN BACKE", "BERGSGET!", "HITTA RYTMEN",
        "MJÖLKSYRA? ☺", "BULLE I TOPPEN", "SER LÄTT UT!", "VEM LUTADE ALLT", "BACKEN ÄR DIN", "DU FIXAR DET", "TITTA INTE UPP", "SVETT ÄR GULD",
        "KROPPEN ORKAR", "ÄNNU STARKARE", "VILKA VADER!", "RULLA PÅ", "EN I TAGET",
    ]
    /// The last bit before the top.
    static let nearTop = [
        "SNART UPPE!", "SNART UPPE {}", "NÄSTAN DÄR!", "SISTA BITEN {}", "ALLT DU HAR!", "NU ELLER ALDRIG", "JAG SER TOPPEN", "GE ALLT {}!",
        "HÅLL UT {}!", "KVAR: LITE",
    ]
    /// Just over the top.
    static let summit = [
        "SNYGGT! ☺", "SNYGGT {}!", "BRAVO {}!", "UPPE!", "VILKEN UTSIKT", "{} VANN!", "DU KLARADE DET", "{} VAR HÄR", "WOW {}!", "HÖGT UPPE ♥",
        "ANDAS UT", "★ {} ★", "NU RULLAR DET",
    ]
    static let sprint = [
        "FULL GAS!", "SPURTA {}!", "NU {}!", "TRYCK PÅ!", "SNABBARE!", "{} ★★★", "KÖR KÖR KÖR", "ALLT NU {}!", "FORT SOM TUSAN", "RAKETEN {}",
    ]
    /// Downhill.
    static let descent = [
        "WIIII!", "WIIII {}!", "HÅLL I HATTEN", "FRI FART", "VILA BENEN", "FLYG {}!", "SUSA PÅ", "VINDEN I HÅRET", "NJUT {} ♥", "GRATIS FART",
        "BELÖNINGEN ♥", "NER KOMMER MAN",
    ]
    /// Quiet stretches: greetings and small surprises.
    static let quiet = [
        "HEJ {}! ☺", "HEJ HEJ {}", "FIN DAG {}?", "{} ♥", "VI GILLAR {}", "DRÖM {}!", "GRYM {}!", "TACK {} ♥", "KUL ATT SE DIG", "FIKA {}?",
        "DRÖM VIDARE", "HEJ DU! ☺", "TITTA UPP!", "NJUT ♥", "PEDLY", "MEDVIND?", "VILKEN DAG!", "BARA CYKLA", "LÄNGE LEVE ♥", "FIKA SNART?",
        "LE LITE ☺", "HÄR ÄR DU", "KANELBULLE?", "ÄLG? VAR?", "AKTA ÄLGEN ☺", "LAGOM FORT", "SÅ HIMLA FINT", "DAGENS BÄSTA", "INGA BILAR ☺",
        "SJUNG HÖGT", "HAR DU DRUCKIT?", "RAK RYGG!", "SLAPPNA AV", "DU ÄR BÄST", "FORTSÄTT SÅ", "MOLNFRITT?", "HELT MAGISKT", "SKOGEN SER DIG",
        "TROLL BOR HÄR", "TYST I SKOGEN", "ÖNSKA NÅGOT ★", "SAGOLAND", "ALLT ÄR BRA ♥", "VÄNSTER HÖGER", "TJENA!", "TJOHO!", "TRAMP TRAMP",
        "HEMMA MEN HÄR", "KATTEN HEJAR", "MER FIKA", "GLAD CYKLIST", "STJÄRNSTOFT ★", "FÖLJ DRÖMMEN", "HUR LÅNGT KVAR?", "SNART FREDAG", "HÄJ ☺",
    ]

    /// Österlen has its own, and no trolls or elk.
    static let osterlen = ["HEJ ÖSTERLEN!", "HEJ SKÅNE ♥", "ÄPPELMUST?", "SILL PÅ MACKA?", "HAVET! ☺", "PÅGATÅG? NEJ!", "SPETTEKAKA?", "ÄPPLEN ♥ {}", "ÅL I DAG?", "RAPSGULT ♥"]
    static let ystad = ["HEJ YSTAD!", "HEJA SKÅNE ♥", "LÖS FALLET!", "SALTA BAD ☺", "59 STENAR", "SKEPP OHOJ!", "FLYGA DRAKE?", "RÖKT SILL?", "TUT I LUREN!", "SPETTKAKA ♥"]
    static let forest = ["ÄLG? VAR?", "AKTA ÄLGEN ☺", "SKOGEN SER DIG", "TROLL BOR HÄR", "TYST I SKOGEN"]

    /// What is written on the quiet stretches of a route.
    static func quiet(place: String?) -> [String] {
        let own = place == "osterlen" ? osterlen : place == "ystad" ? ystad : []
        return own.isEmpty ? quiet : own + own + quiet.filter { !forest.contains($0) }
    }

    public static let all: [String] = climb + nearTop + summit + sprint + descent + quiet + osterlen + ystad
    /// More letters than this get too narrow to read.
    static let longest = 15

    /// The lines that can be painted for this rider, names filled in.
    static func lines(_ words: [String], name: String?) -> [String] {
        words.compactMap { w in
            guard w.contains("{}") else { return w }
            guard let name else { return nil }
            let t = w.replacingOccurrences(of: "{}", with: name)
            return t.count <= longest ? t : nil
        }
    }
}
