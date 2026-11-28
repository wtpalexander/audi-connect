//
//  VehicleInformationResponse.swift
//  AudiConnect
//
//  Created by William Alexander on 18/01/2025.
//

import Foundation

public struct VehicleInformationResponse: Decodable {
    public let data: Data
}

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
            renderPictures.lazy.compactMap(\.url).first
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
