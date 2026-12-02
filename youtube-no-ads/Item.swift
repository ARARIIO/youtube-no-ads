//
//  Item.swift
//  youtube-no-ads
//
//  Created by Artur on 02.12.2026.
//

import Foundation
import SwiftData

@Model
final class Item {
    var timestamp: Date
    
    init(timestamp: Date) {
        self.timestamp = timestamp
    }
}
