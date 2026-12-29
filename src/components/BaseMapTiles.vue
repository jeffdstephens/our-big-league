<script setup>
import { LTileLayer } from '@vue-leaflet/vue-leaflet'

const tileOptions = { className: 'base-map-tiles' }
</script>

<template>
  <l-tile-layer
    url="https://tile.openstreetmap.org/{z}/{x}/{y}.png"
    layer-type="base"
    name="OpenStreetMap"
    :max-zoom="19"
    :options="tileOptions"
    attribution='&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors'
  />
</template>

<style>
/* Mute the standard OSM palette so markers stand out */
.base-map-tiles {
  filter: grayscale(1) brightness(1.08) contrast(0.85);
}
</style>
