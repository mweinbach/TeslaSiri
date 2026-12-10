import Foundation

/// Older Open Trunk shortcuts omit the direction. Never turn an unknown value into an open request.
enum FleetTrunkCommand {
    case openFront, openRear, closeRear

    init?(_ params: [String: FleetControlValue]) {
        switch (params["which_trunk"]?.queryValue, params["command"]?.queryValue ?? "open") {
        case ("front", "open"): self = .openFront
        case ("rear", "open"): self = .openRear
        case ("rear", "close"): self = .closeRear
        default: return nil
        }
    }
}

/// Shared by the app and extension. Each client handles its own credentials, timeouts and response.
public struct TessieControlCommand: Sendable {
    public let name: String
    public let query: [URLQueryItem]

    private static let direct = [
        "auto_conditioning_start": "start_climate",
        "auto_conditioning_stop": "stop_climate",
        "charge_port_door_close": "close_charge_port",
        "charge_port_door_open": "open_charge_port",
        "charge_start": "start_charging",
        "charge_stop": "stop_charging",
        "door_lock": "lock",
        "door_unlock": "unlock",
        "flash_lights": "flash",
        "honk_horn": "honk"
    ]

    private static let schemas = [
        "actuate_trunk": ["which_trunk"],
        "navigation_request": ["value"],
        "remote_defrost": ["on"],
        "set_bioweapon_mode": ["on"],
        "set_charge_limit": ["percent"],
        "set_charging_amps": ["amps"],
        "set_pet_mode": ["on"],
        "set_seat_cool": ["seat", "level"],
        "set_seat_heat": ["seat", "level"],
        "steering_wheel_heater": ["on"],
        "set_sentry_mode": ["on"],
        "set_temps": ["driver_temp", "passenger_temp"],
        "window_control": ["command"]
    ]

    public static let controlActions = FleetControlActionsInfo(
        actions: (Array(direct.keys) + Array(schemas.keys)).sorted(),
        chargeActions: ["charge_port_door_close", "charge_port_door_open", "charge_start", "charge_stop", "set_charge_limit", "set_charging_amps"],
        schemas: schemas
    )

    public init(action: String, params: [String: FleetControlValue]) throws {
        if let direct = Self.direct[action] {
            name = direct
            query = []
            return
        }

        var invalidParameters: FleetKitError {
            .api(String(localized: "The parameters for \(action) are invalid.", bundle: .module, comment: "Invalid vehicle command parameters."))
        }
        func required(_ key: String) throws -> URLQueryItem {
            guard let value = params[key]?.queryValue, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw invalidParameters
            }
            return URLQueryItem(name: key, value: value)
        }
        func enabled() throws -> Bool {
            guard let on = params["on"]?.booleanValue else { throw invalidParameters }
            return on
        }

        var items: [URLQueryItem] = []
        switch action {
        case "actuate_trunk":
            // activate_rear_trunk toggles, so a repeated close could open a locked car.
            switch FleetTrunkCommand(params) {
            case .openFront: name = "open_front_trunk"
            case .openRear: name = "open_rear_trunk"
            case .closeRear: name = "close_rear_trunk"
            case nil: throw invalidParameters
            }
        case "window_control":
            switch params["command"]?.queryValue {
            case "vent": name = "vent_windows"
            case "close": name = "close_windows"
            default: throw invalidParameters
            }
        case "set_charge_limit":
            name = action
            items = [try required("percent")]
        case "set_charging_amps":
            name = action
            items = [try required("amps")]
        case "set_seat_heat", "set_seat_cool":
            name = action
            items = try [required("seat"), required("level")]
        case "steering_wheel_heater":
            name = try enabled() ? "start_steering_wheel_heater" : "stop_steering_wheel_heater"
        case "set_temps":
            name = "set_temperatures"
            guard let temperature = params["driver_temp"] ?? params["passenger_temp"],
                  temperature.numericValue?.isFinite == true else { throw invalidParameters }
            items = [URLQueryItem(name: "temperature", value: temperature.queryValue)]
        case "remote_defrost":
            name = try enabled() ? "start_max_defrost" : "stop_max_defrost"
        case "set_pet_mode":
            name = "set_climate_keeper_mode"
            items = [URLQueryItem(name: "mode", value: try enabled() ? "2" : "0")]
        case "set_bioweapon_mode":
            name = action
            items = [URLQueryItem(name: "on", value: String(try enabled()))]
        case "set_sentry_mode":
            name = try enabled() ? "enable_sentry" : "disable_sentry"
        case "navigation_request":
            name = "share"
            items = [try required("value")]
            if let locale = params["locale"]?.queryValue, !locale.isEmpty {
                items.append(URLQueryItem(name: "locale", value: locale))
            }
        default:
            throw FleetKitError.unsupportedAction(action)
        }
        query = items
    }
}
