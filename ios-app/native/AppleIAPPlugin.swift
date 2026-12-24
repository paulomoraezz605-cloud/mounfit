import Foundation
import Capacitor
import StoreKit

// Assinatura pela Apple (StoreKit 2). O app chama pelo nome "AppleIAP".
// Toda compra leva o id do usuário do MounFit (appAccountToken), para o servidor
// saber de quem é a assinatura. O comprovante (JWS) vai para o servidor, que
// confirma tudo direto com a Apple antes de liberar.
@objc(AppleIAPPlugin)
public class AppleIAPPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "AppleIAPPlugin"
    public let jsName = "AppleIAP"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "getProduct", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "purchase", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "restore", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "entitlements", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "manage", returnType: CAPPluginReturnPromise)
    ]
    private var updatesTask: Task<Void, Never>?

    override public func load() {
        // Renovações e compras aprovadas depois (ex.: "Pedir para comprar") chegam aqui.
        updatesTask = Task.detached { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result { await t.finish() }
                self?.notifyListeners("transaction", data: ["jws": result.jwsRepresentation])
            }
        }
    }

    deinit { updatesTask?.cancel() }

    @objc func getProduct(_ call: CAPPluginCall) {
        let id = call.getString("id") ?? ""
        Task {
            do {
                guard let p = try await Product.products(for: [id]).first else {
                    call.reject("produto_indisponivel"); return
                }
                call.resolve([
                    "id": p.id,
                    "displayName": p.displayName,
                    "description": p.description,
                    "displayPrice": p.displayPrice
                ])
            } catch {
                call.reject(error.localizedDescription)
            }
        }
    }

    @objc func purchase(_ call: CAPPluginCall) {
        let id = call.getString("id") ?? ""
        let token = call.getString("accountToken").flatMap { UUID(uuidString: $0) }
        Task {
            do {
                guard let p = try await Product.products(for: [id]).first else {
                    call.reject("produto_indisponivel"); return
                }
                var options: Set<Product.PurchaseOption> = []
                if let token = token { options.insert(.appAccountToken(token)) }
                let result = try await p.purchase(options: options)
                switch result {
                case .success(let verification):
                    if case .verified(let t) = verification { await t.finish() }
                    call.resolve(["status": "success", "jws": verification.jwsRepresentation])
                case .userCancelled:
                    call.resolve(["status": "cancelled"])
                case .pending:
                    call.resolve(["status": "pending"])
                @unknown default:
                    call.resolve(["status": "unknown"])
                }
            } catch {
                call.reject(error.localizedDescription)
            }
        }
    }

    // "Restaurar compras": sincroniza com a Apple e devolve as assinaturas ativas.
    @objc func restore(_ call: CAPPluginCall) {
        Task {
            var synced = true
            do { try await AppStore.sync() } catch { synced = false }
            var list: [String] = []
            for await r in Transaction.currentEntitlements { list.append(r.jwsRepresentation) }
            call.resolve(["jws": list, "synced": synced])
        }
    }

    // Assinaturas ativas, sem pedir nada ao usuário.
    @objc func entitlements(_ call: CAPPluginCall) {
        Task {
            var list: [String] = []
            for await r in Transaction.currentEntitlements { list.append(r.jwsRepresentation) }
            call.resolve(["jws": list])
        }
    }

    // Abre a tela da Apple para gerenciar/cancelar a assinatura.
    @objc func manage(_ call: CAPPluginCall) {
        Task { @MainActor in
            if let scene = self.bridge?.viewController?.view.window?.windowScene {
                do { try await AppStore.showManageSubscriptions(in: scene) } catch {}
                call.resolve()
            } else if let url = URL(string: "https://apps.apple.com/account/subscriptions") {
                await UIApplication.shared.open(url)
                call.resolve()
            } else {
                call.resolve()
            }
        }
    }
}
