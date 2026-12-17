import Foundation
import UIKit
import StoreKit
import Capacitor

// Link de compra externa (Brasil) com a API oficial da Apple:
// 1) confere se o aparelho/loja pode usar (iOS 26.5+, loja do Brasil)
// 2) mostra o aviso obrigatório da Apple
// 3) devolve o token da Apple (para o relatório mensal) e abre o checkout no Safari
@objc(ExternalPurchasePlugin)
public class ExternalPurchasePlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "ExternalPurchasePlugin"
    public let jsName = "ExternalPurchase"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "isEligible", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "open", returnType: CAPPluginReturnPromise)
    ]

    @objc func isEligible(_ call: CAPPluginCall) {
        Task {
            var ok = false
            if #available(iOS 18.1, *) {
                if AppStore.canMakePayments {
                    ok = await ExternalPurchaseCustomLink.isEligible
                }
            }
            call.resolve(["eligible": ok])
        }
    }

    @objc func open(_ call: CAPPluginCall) {
        guard let urlStr = call.getString("url"), let url = URL(string: urlStr),
              url.scheme == "https" else {
            call.reject("url inválida"); return
        }
        Task { @MainActor in
            guard #available(iOS 18.1, *) else { call.resolve(["opened": false]); return }
            do {
                guard AppStore.canMakePayments, await ExternalPurchaseCustomLink.isEligible else {
                    call.resolve(["opened": false, "reason": "not_eligible"]); return
                }
                let result = try await ExternalPurchaseCustomLink.showNotice(type: .browser)
                switch result {
                case .continued:
                    var tokens: [String: String] = [:]
                    for kind in ["ACQUISITION", "SERVICES"] {
                        if let t = try? await ExternalPurchaseCustomLink.token(for: kind) {
                            tokens[kind] = t.value
                        }
                    }
                    await UIApplication.shared.open(url)
                    call.resolve(["opened": true, "tokens": tokens])
                default:
                    call.resolve(["opened": false, "reason": "cancelled"])
                }
            } catch {
                call.reject("erro: \(error.localizedDescription)")
            }
        }
    }
}
