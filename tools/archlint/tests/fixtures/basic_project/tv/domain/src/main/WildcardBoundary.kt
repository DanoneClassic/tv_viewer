package dev.tvcast.domain

// domain's allow list has "kotlin.*" but not "kotlinx.*". This import
// must be reported as a violation: the wildcard boundary must not let
// "kotlin.*" swallow "kotlinx.coroutines...".
import kotlinx.coroutines.flow.Flow

class WildcardBoundary(val flow: Flow<Int>)
