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
        /// Audi may return `null` for these, so they're optional.
        public let core: Core?
        public let classification: Classification?
        public let renderPictures: [RenderPicture]
        public let media: Media

        enum CodingKeys: String, CodingKey {
            case core, classification, renderPictures, media
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            core = try container.decodeIfPresent(Core.self, forKey: .core)
            classification = try container.decodeIfPresent(Classification.self, forKey: .classification)
            renderPictures = try container.decodeIfPresent([RenderPicture].self, forKey: .renderPictures) ?? []
            media = try container.decode(Media.self, forKey: .media)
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
        public let mediaType: String
        public let url: URL
    }
    
    struct Media: Decodable {
        public let shortName: String
        public let longName: String
    }
}
