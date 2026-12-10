import AppIntents
import Foundation

struct CarControlStep: Sendable {
    let action: String
    let label: String
    let params: [String: FleetControlValue]
    let needsConfirmation: Bool
    /// `true` when `auto_conditioning_start` was inserted automatically as a prerequisite
    /// for another cabin setting rather than explicitly requested via `climateOn = true`.
    let isImplicitHVACStart: Bool

    init(
        _ action: String,
        _ label: String,
        _ params: [String: FleetControlValue] = [:],
        confirm: Bool = false,
        isImplicitHVACStart: Bool = false
    ) {
        self.action = action
        self.label = label
        self.params = params
        self.needsConfirmation = confirm
        self.isImplicitHVACStart = isImplicitHVACStart
    }

    /// Commands safe to dispatch with `wait_for_completion=false` when Tessie reports the car is
    /// asleep and the command is the only one being sent. A lone seat or steering wheel heat
    /// step only happens when turning it off (turning one on also starts HVAC) or when HVAC is
    /// already running, in which case the car is awake and the command goes out synchronously.
    var isAsyncWakeEligible: Bool {
        switch action {
        case "auto_conditioning_start", "auto_conditioning_stop", "remote_defrost", "set_pet_mode",
             "set_bioweapon_mode", "set_seat_heat", "set_seat_cool", "steering_wheel_heater":
            true
        default:
            false
        }
    }

    static func climateStart(implicit: Bool) -> Self {
        .init(
            "auto_conditioning_start",
            String(localized: "climate on", bundle: .module, comment: "Short step label for turning cabin climate on."),
            isImplicitHVACStart: implicit
        )
    }

    static func temperature(_ celsius: Double, label: String) -> Self {
        .init("set_temps", label, ["driver_temp": .double(celsius), "passenger_temp": .double(celsius)])
    }

    static func steeringWheelHeat(_ on: Bool) -> Self {
        let label = on
            ? String(localized: "steering wheel heat on", bundle: .module, comment: "Short step label for turning steering wheel heat on.")
            : String(localized: "steering wheel heat off", bundle: .module, comment: "Short step label for turning steering wheel heat off.")
        return .init("steering_wheel_heater", label, ["on": .bool(on)])
    }
}

/// Only provider-acknowledged steps can update Siri results and climate cards.
struct CarControlRunOutcome: Sendable {
    struct Failure: Sendable {
        let step: CarControlStep
        let error: any Error
    }

    /// Steps the provider accepted, in the order they were sent.
    var accepted: [CarControlStep] = []
    /// The step that failed after at least one earlier step was accepted.
    var failure: Failure?
    /// Steps that were never sent because an earlier step failed.
    var notSent: [CarControlStep] = []
    /// `.wakingVehicle` only when a lone step went out before a sleeping car woke.
    var deliveryState: VehicleCommandDeliveryState = .confirmed

    /// Time of the recent observation or receipt used to skip an implicit climate start.
    var existingStartAnchor: Date?

    var startedClimate: Bool { accepted.contains { $0.action == "auto_conditioning_start" } }
    var acceptedTarget: Double? { accepted.first { $0.action == "set_temps" }?.params["driver_temp"]?.numericValue }
    var acceptedDetail: String { accepted.map(\.label).joined(separator: ", ") }

    /// A spoken summary that names what was applied, what failed, and what was not sent,
    /// or `nil` when every step was accepted.
    func partialFailureSummary(vehicleName: String) -> String? {
        guard let failure else { return nil }
        let acceptedList = acceptedDetail
        // Error messages are usually full sentences; the summary supplies the period.
        var errorMessage = FleetKitError.readableBySiri(failure.error).localizedDescription
        if errorMessage.hasSuffix(".") { errorMessage.removeLast() }
        if notSent.isEmpty {
            return String(
                localized: "\(vehicleName) accepted: \(acceptedList). I couldn't confirm \(failure.step.label): \(errorMessage).",
                bundle: .module,
                comment: "Siri summary when a multi-step vehicle command partially succeeded and had no remaining skipped steps. Placeholders: vehicle name, accepted steps, failed step, error description."
            )
        }
        let notSentList = notSent.map(\.label).joined(separator: ", ")
        return String(
            localized: "\(vehicleName) accepted: \(acceptedList). I couldn't confirm \(failure.step.label): \(errorMessage). Not sent: \(notSentList).",
            bundle: .module,
            comment: "Siri summary when a multi-step vehicle command partially succeeded and skipped remaining steps. Placeholders: vehicle name, accepted steps, failed step, error description, skipped steps."
        )
    }

    func climateCard(for vehicle: FleetVehicleInfo, scope: String?, summary: String) -> ClimateControlSnippetIntent {
        ClimateControlSnippetIntent(
            vehicle: VehicleEntity(id: vehicle.vin, name: vehicle.name),
            appliedSummary: summary,
            scope: scope,
            running: startedClimate || existingStartAnchor != nil ? true : nil,
            targetCelsius: acceptedTarget,
            deliveryState: deliveryState,
            confirmedStart: startedClimate,
            existingStartAnchor: existingStartAnchor
        )
    }

    func result(
        for vehicle: FleetVehicleInfo,
        action: String,
        log: FleetIntentLog,
        appliedValue: String? = nil,
        confirmed: String? = nil,
        wakingAction: String? = nil
    ) -> VehicleCommandResultEntity {
        let detail = acceptedDetail
        let summary = partialFailureSummary(vehicleName: vehicle.name) ?? deliveryState.summary(
            vehicleName: vehicle.name,
            wakingAction: wakingAction ?? String(localized: "apply: \(detail)", bundle: .module, comment: "Infinitive action phrase in wake-up message listing requested car controls."),
            confirmed: confirmed ?? String(localized: "\(vehicle.name) accepted: \(detail).", bundle: .module, comment: "Siri confirmation listing vehicle controls accepted by the car.")
        )
        if let failure {
            _ = log.failure(failure.error)
        } else {
            log.success("completed \(accepted.count) requested car controls (\(deliveryState.rawValue))")
        }
        let result = VehicleCommandResultEntity(
            vehicle: vehicle,
            action: action,
            succeeded: failure == nil,
            deliveryState: deliveryState,
            appliedValue: failure == nil ? appliedValue ?? detail : detail,
            summary: summary
        )
        result.acceptedChanges = accepted.map(\.label)
        result.unconfirmedChange = failure?.step.label
        result.unsentChanges = notSent.map(\.label)
        return result
    }
}

enum CarControlStepRunner {
    /// Tesla processes commands serially. A dependent step must wait for the car to wake
    /// and acknowledge its prerequisite. Only a single independent step can be queued.
    static func run(_ steps: [CarControlStep], service: FleetIntentService, vin: String) async throws -> CarControlRunOutcome {
        var outcome = CarControlRunOutcome()
        if steps.count > 1, steps.first?.isImplicitHVACStart == true {
            outcome.existingStartAnchor = await service.climateRunningAnchor(vin: vin)
        }
        let first = outcome.existingStartAnchor == nil ? 0 : 1
        for index in steps.indices.dropFirst(first) {
            try Task.checkCancellation()
            let step = steps[index]
            do {
                outcome.deliveryState = try await service.runControl(
                    action: step.action,
                    vin: vin,
                    params: step.params,
                    humanName: step.label,
                    allowAsyncWake: steps.count == 1 && step.isAsyncWakeEligible
                )
                outcome.accepted.append(step)
            } catch {
                try Task.checkCancellation()
                guard !outcome.accepted.isEmpty, !(error is CancellationError),
                      (error as? URLError)?.code != .cancelled else { throw error }
                outcome.failure = .init(step: step, error: error)
                outcome.notSent = Array(steps[(index + 1)...])
                break
            }
        }
        return outcome
    }
}

extension LongRunningIntent {
    /// Validate the entire request and ask once before sending even its first change.
    func runCarControl(
        _ steps: [CarControlStep],
        on vehicle: FleetVehicleInfo,
        service: FleetIntentService,
        progressDescription: String? = nil
    ) async throws -> CarControlRunOutcome {
        let available = try await service.controlActions(for: vehicle)
        if let unavailable = steps.first(where: { !available.supports($0.action) }) {
            throw FleetKitError.unsupportedAction(unavailable.label)
        }
        let sensitive = steps.filter(\.needsConfirmation).map(\.label)
        if !sensitive.isEmpty {
            let description = sensitive.formatted(.list(type: .and))
            try await confirmWithSafetyGate(
                dialog: IntentDialog(
                    LocalizedStringResource(
                        "Confirm these changes to \(vehicle.name): \(description)?",
                        bundle: FleetKitLocalization.bundleDescription,
                        comment: "Confirmation prompt listing sensitive vehicle control changes."
                    )
                )
            )
        }

        return try await performSandboxAwareBackgroundTask(
            description: progressDescription ?? String(
                localized: "Controlling \(vehicle.name)",
                bundle: .module,
                comment: "Progress label while running one or more vehicle control commands."
            )
        ) {
            try await CarControlStepRunner.run(steps, service: service, vin: vehicle.vin)
        }
    }
}
