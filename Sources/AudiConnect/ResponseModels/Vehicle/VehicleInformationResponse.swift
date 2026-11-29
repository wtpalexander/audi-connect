//
//  VehicleInformationResponse.swift
//  AudiConnect
//
//  Created by William Alexander on 18/01/2025.
//

import Foundation

public struct VehicleInformationResponse: Decodable {
    public let data: Data

    /// Render types to request, best first. `MYAPN1NB` is a 1200×600 side-on
    /// render; the rest are the ones the myAudi portal asks for, as fallbacks.
    static let preferredRenderMediaTypes = ["MYAPN1NB", "MYAPN8NB", "MYAPN3NB", "MS_MYP5"]

    /// Whether Audi returned a model name or an image (it sometimes returns neither).
    var hasVehicleDetails: Bool {
        let vehicle = data.userVehicle.vehicle
        return vehicle.modelName != nil || vehicle.imageURL != nil
    }
}

/// Audi didn't return any vehicle information after several attempts.
struct VehicleInformationUnavailableError: Error {}

public extension VehicleInformationResponse {
    struct Data: Decodable {
        public let userVehicle: UserVehicle
    }
}

public extension VehicleInformationResponse.Data {
    struct UserVehicle: Decodable {
        public let vehicle: Vehicle
    }
}

public extension VehicleInformationResponse.Data.UserVehicle {
    struct Vehicle: Decodable {
        /// Audi's vehicle data service sometimes fails for a vehicle, returning
        /// `null` for every field alongside a GraphQL error, so all of these are optional.
        public let core: Core?
        public let classification: Classification?
        public let renderPictures: [RenderPicture]
        public let media: Media?

        /// The model name (e.g. "A3 Sportback"), if Audi returned one.
        public var modelName: String? {
            [media?.shortName, media?.longName, classification?.modelRange]
                .compactMap { $0 }
                .first { !$0.isEmpty }
        }

        /// A render of the vehicle, if Audi returned one.
        public var imageURL: URL? {
            let preferred = VehicleInformationResponse.preferredRenderMediaTypes
            return renderPictures
                .filter { $0.url != nil }
                .min { rank($0, in: preferred) < rank($1, in: preferred) }?
                .url
        }

        private func rank(_ picture: RenderPicture, in preferred: [String]) -> Int {
            picture.mediaType.flatMap { preferred.firstIndex(of: $0) } ?? preferred.count
        }

        enum CodingKeys: String, CodingKey {
            case core, classification, renderPictures, media
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            core = try container.decodeIfPresent(Core.self, forKey: .core)
            classification = try container.decodeIfPresent(Classification.self, forKey: .classification)
            renderPictures = try container.decodeIfPresent([RenderPicture].self, forKey: .renderPictures) ?? []
            media = try container.decodeIfPresent(Media.self, forKey: .media)
        }
    }
}

public extension VehicleInformationResponse.Data.UserVehicle {
    struct Core: Decodable {
        public let modelYear: Int?
    }
    
    struct Classification: Decodable {
        public let modelRange: String?
    }
    
    struct RenderPicture: Decodable {
        public let mediaType: String?
        public let url: URL?
    }
    
    struct Media: Decodable {
        public let shortName: String?
        public let longName: String?
    }
}
