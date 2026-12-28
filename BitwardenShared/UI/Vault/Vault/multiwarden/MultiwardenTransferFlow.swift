import BitwardenKit
import BitwardenResources
import BitwardenSdk

// MARK: - MultiwardenTransferFlow

/// Multiwarden: "Copy or move to account" in an item's menu: asks which account and what to do, and
/// tells how it ended.
///
@MainActor
struct MultiwardenTransferFlow {
    // MARK: Properties

    /// Shows the questions, and closes the item's screen when the item is gone.
    let coordinator: AnyCoordinator<VaultItemRoute, VaultItemEvent>

    /// Copies and moves items.
    var transfer: MultiwardenTransfer? = .shared

    // MARK: Methods

    /// Asks which account an item of the account in scope goes to.
    ///
    /// - Parameter cipher: The item.
    ///
    func start(with cipher: CipherView) async {
        guard let id = cipher.id, let (source, targets) = await transfer?.accounts(for: cipher) else { return }
        guard let first = targets.first else {
            coordinator.showAlert(.defaultAlert(title: MultiwardenStrings.transferNotAllowed))
            return
        }

        let canMove = cipher.organizationId == nil
        // With one other account there is nothing to choose.
        guard targets.count > 1 else {
            confirm(itemId: id, canMove: canMove, from: source, to: first)
            return
        }
        let buttons = targets.map { target in
            AlertAction(title: target.scope.name, style: .default) { _ in
                confirm(itemId: id, canMove: canMove, from: source, to: target)
            }
        }
        coordinator.showAlert(Alert(
            title: MultiwardenStrings.transfer,
            // Says which account the item is in now.
            message: "\(cipher.name)\n\(source.scope.name)",
            preferredStyle: .actionSheet,
            alertActions: buttons + [AlertAction(title: Localizations.cancel, style: .cancel)],
        ))
    }

    // MARK: Private Methods

    /// Asks whether to copy or move the item. An organization's item can only be copied.
    ///
    private func confirm(
        itemId id: String,
        canMove: Bool,
        from source: MultiwardenAccount,
        to target: MultiwardenAccount,
    ) {
        func action(_ title: String, isMove: Bool) -> AlertAction {
            AlertAction(title: title, style: .default) { _ in
                await run(itemId: id, from: source, to: target, isMove: isMove)
            }
        }
        let hint = canMove ? MultiwardenStrings.transferDescription : MultiwardenStrings.transferCopyOnly
        coordinator.showAlert(Alert(
            title: MultiwardenStrings.transfer,
            message: "\(source.scope.name) → \(target.scope.name)\n\n\(hint)",
            alertActions: [action(Localizations.copy, isMove: false)]
                + (canMove ? [action(Localizations.move, isMove: true)] : [])
                + [AlertAction(title: Localizations.cancel, style: .cancel)],
        ))
    }

    /// Copies or moves the item and tells how it ended.
    ///
    private func run(
        itemId id: String,
        from source: MultiwardenAccount,
        to target: MultiwardenAccount,
        isMove: Bool,
    ) async {
        guard let transfer else { return }
        coordinator.showLoadingOverlay(LoadingOverlayState(title: MultiwardenStrings.transferBusy))
        let result = await transfer.transfer(itemId: id, from: source, to: target, isMove: isMove)
        coordinator.hideLoadingOverlay()

        let message = MultiwardenStrings.transferResult(result, account: target.scope.name)
        coordinator.showAlert(.defaultAlert(title: message)) {
            guard result == .moved else { return }
            coordinator.navigate(to: .dismiss())
        }
    }
}
