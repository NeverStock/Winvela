import AppKit

// Keep the setting independent of the OS language and of the remote keyboard.
final class Language {
    static let supported:[(String,String)]=[
        ("de","Deutsch"),("en","English"),("es","Español"),("fr","Français"),
        ("it","Italiano"),("pl","Polski"),("pt","Português"),("tr","Türkçe"),
        ("ru","Русский"),("uk","Українська"),("hy","Հայերեն"),("hi","हिन्दी"),
        ("zh-Hans","简体中文"),("zh-Hant","繁體中文"),("ja","日本語"),("ko","한국어")
    ]
    static let shared=Language()
    private(set) var selection="auto"
    private(set) var code="en"
    private var bundle:Bundle?
    private init(){
        #if PREVIEW
        choose("ru",persist:false)
        #else
        choose(UserDefaults.standard.string(forKey:"InterfaceLanguage") ?? "auto",persist:false)
        #endif
    }
    static func resolve(_ languages:[String])->String{
        for tag in languages {
            let pieces=tag.replacingOccurrences(of:"_",with:"-").lowercased().split(separator:"-")
            guard let base=pieces.first else{continue}
            if base=="zh" {
                if pieces.contains("hans"){return "zh-Hans"}
                return pieces.contains(where:{["hant","tw","hk","mo"].contains($0)}) ? "zh-Hant":"zh-Hans"
            }
            if let match=supported.first(where:{$0.0==base}) {return match.0}
        }
        return "en"
    }
    func choose(_ requested:String,persist:Bool=true){
        selection=Self.supported.contains{$0.0==requested} ? requested:"auto"
        code=selection=="auto" ? Self.resolve(Locale.preferredLanguages):selection
        #if PREVIEW
        let root=URL(fileURLWithPath:ProcessInfo.processInfo.environment["WINVELA_TEST_LOCALES"]!)
        #else
        let root=Bundle.main.resourceURL!
        if persist {UserDefaults.standard.set(selection,forKey:"InterfaceLanguage")}
        #endif
        bundle=Bundle(url:root.appendingPathComponent(code+".lproj"))
    }
    func text(_ key:String)->String {
        bundle?.localizedString(forKey:key,value:nil,table:nil) ?? NSLocalizedString(key,comment:"")
    }
}

// All lookups are performed by the UI. The network layer returns message IDs.
func L(_ key:String)->String { Language.shared.text(key) }
func L(_ key:String,_ argument:String)->String {String(format:L(key),argument)}
func messageText(_ message:String)->String {
    message.split(separator:"\n").map{line in
        let raw=String(line)
        return raw.hasPrefix("error.") ? L(raw):raw
    }.joined(separator:" ")
}
