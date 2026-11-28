//
//  AudiConnectCLT.swift
//  AudiConnect
//
//  Created by William Alexander on 16/01/2025.
//

import ArgumentParser
import Foundation
import AudiConnect

@main
struct AudiConnectCLT: AsyncParsableCommand {
    
    static let configuration = CommandConfiguration(
        abstract: "A command-line tool to call and interact with Audi Connect services.",
        version: "0.1.0",
        subcommands: [
            ListVehicles.self,
            VehicleInformation.self,
            VehicleStatus.self,
            WebLogin.self
        ],
        defaultSubcommand: ListVehicles.self
    )
    
    struct Options: ParsableArguments {
        @Option(help: ArgumentHelp("Your AudiConnect username (registered email)."))
        var username: String
        
        @Option(help: ArgumentHelp("Your AudiConnect password."))
        var password: String
        
        @Option(help: ArgumentHelp("Your country code"))
        var country: String = "GB"
        
        @Flag
        var verbose: Bool = false
    }
}

extension AudiConnectCLT {
    
    struct ListVehicles: AsyncParsableCommand {
        
        @OptionGroup()
        var options: Options
        
        func run() async throws {
            let audiConnect = AudiConnect(
                username: options.username,
                password: options.password,
                country: options.country,
                model: .standard,
                isDebugLoggingEnabled: options.verbose
            )
            let vehicles = try await audiConnect.getVehicles()
            print("Vehicles", vehicles, separator: "\n")
        }
    }
}

extension AudiConnectCLT {
    
    struct VehicleInformation: AsyncParsableCommand {
        
        struct Options: ParsableArguments {
            @Option(help: ArgumentHelp("Your AudiConnect username (registered email)."))
            var username: String
            
            @Option(help: ArgumentHelp("Your AudiConnect password."))
            var password: String
            
            @Option(help: ArgumentHelp("Your country code"))
            var country: String = "GB"
            
            @Argument(help: ArgumentHelp("The VIN of the vehicle to retrieve information for."))
            var vin: String
            
            @Flag
            var verbose: Bool = false
        }
        
        @OptionGroup()
        var options: Options
        
        func run() async throws {
            let audiConnect = AudiConnect(
                username: options.username,
                password: options.password,
                country: options.country,
                model: .standard,
                isDebugLoggingEnabled: options.verbose
            )
            let vehicleInformation = try await audiConnect.getVehicleInformation(vin: options.vin)
            print("Vehicle Information", vehicleInformation, separator: "\n")
        }
    }
}

extension AudiConnectCLT {
    
    struct VehicleStatus: AsyncParsableCommand {
        
        struct Options: ParsableArguments {
            @Option(help: ArgumentHelp("Your AudiConnect username (registered email)."))
            var username: String
            
            @Option(help: ArgumentHelp("Your AudiConnect password."))
            var password: String
            
            @Option(help: ArgumentHelp("Your country code"))
            var country: String = "GB"
            
            @Argument(help: ArgumentHelp("The VIN of the vehicle to retrieve information for."))
            var vin: String
            
            @Flag
            var verbose: Bool = false
        }
        
        @OptionGroup()
        var options: Options
        
        func run() async throws {
            let audiConnect = AudiConnect(
                username: options.username,
                password: options.password,
                country: options.country,
                model: .standard,
                isDebugLoggingEnabled: options.verbose
            )
            let vehicleStatus = try await audiConnect.getVehicleStatus(vin: options.vin)
            print("Vehicle Status", vehicleStatus, separator: "\n")
        }
    }
}

extension AudiConnectCLT {

    /// Signs in on Audi's web page (required for European and Canadian accounts),
    /// then lists vehicles and their mileage.
    struct WebLogin: AsyncParsableCommand {

        static let configuration = CommandConfiguration(
            commandName: "web-login",
            abstract: "Sign in on Audi's web page, then list vehicles and mileage."
        )

        @Option(help: ArgumentHelp("Your country code"))
        var country: String = "GB"

        @Flag
        var verbose: Bool = false

        func run() async throws {
            let request = try AudiConnectWebLogin.makeRequest(country: country)
            print("""
            1. Open this URL in your browser and sign in to myAudi:

            \(request.url.absoluteString)

            2. After signing in, the browser will try to open a localhost page and show a connection error. That's expected.
            3. Copy the full URL from the address bar (it starts with \(AudiConnectWebLogin.redirectURI.absoluteString)) and paste it here, then press Return:
            """)
            guard let line = readLine(), let callbackURL = URL(string: line.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                throw ValidationError("That doesn't look like a URL.")
            }

            let tokens = try await AudiConnectWebLogin.exchange(callbackURL: callbackURL, for: request)
            print("✅ Signed in. Access token expires \(tokens.expiresAt).")

            let audiConnect = AudiConnect(tokens: tokens, country: country, isDebugLoggingEnabled: verbose)

            let vehicles = try await audiConnect.getVehicles()
            print("✅ Found \(vehicles.count) vehicle(s).")

            for vehicle in vehicles {
                let maskedVIN = "…" + vehicle.vin.suffix(4)
                do {
                    let information = try await audiConnect.getVehicleInformation(vin: vehicle.vin)
                    print("✅ \(maskedVIN): \(information.data.userVehicle.vehicle.modelName ?? "model unavailable")")
                } catch {
                    print("❌ \(maskedVIN) information failed:", error)
                }
                do {
                    let status = try await audiConnect.getVehicleStatus(vin: vehicle.vin)
                    print("✅ \(maskedVIN) odometer: \(status.measurements.odometerStatus.value.odometer) km")
                } catch {
                    print("❌ \(maskedVIN) status failed:", error)
                }
            }
        }
    }
}
