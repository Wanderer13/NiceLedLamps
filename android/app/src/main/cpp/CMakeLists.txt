cmake_minimum_required(VERSION 3.22.1)
project(arp_lookup)

add_library(arp_lookup SHARED arp_lookup.c)
find_library(log-lib log)
target_link_libraries(arp_lookup ${log-lib})
