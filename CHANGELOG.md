# Changelog

All notable changes to this project will be documented in this file.

This project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## v1.0.7

* Improvements
  * `ArcGIS.AsyncJob.await/2` provides a simple way to wait for an asyncronous job to complete,
    encapsulating the necessary polling as well as extracting the result.
* Janitorial
  * Various typo fixes in documentation and code
  * DRY'ing of some common patterns in the code, such as constructing user-specific endpoint URLs

## v1.0.6

Re-release of v1.0.5 due to packaging issue. No changes.

## v1.0.5

* Improvements
  * Add the owner to `ArcGIS.Feature.Service`
  * Only look up service owner in `ArcGIS.Feature.Service.create/3` if not present

## v1.0.4

* Fixes
  * Serialization of spatial references in queries
  * Small fixes to tests and docs

## v1.0.3

* Improvements
  * Added `name`, `cdn_url`, `properties`, and `helper_services` to the `ArcGIS.Portal` struct, which are parsed from
    the Portal's `self` endpoint when a portal struct is passed to `ArcIGS.Portal.discover/2`.
  * Added `storage_quota` to the `ArcGIS.User` struct, and introduced `ArcGIS.User.subscriptions/2` which
    returns the active subscriptions associated with a token.
  * Added `ArcGIS.Feature.Service.admin_url/2` which returns the aministration URL for a given service
  * Added `ArcGIS.Feature.Service.add_to_definition/2` which allows updating the service definition, such
    as adding new or modifying existing layers and tables.

## v1.0.2

* Fixes
  * Small refactors in `ArcGIS.Portal.Item.update/3`, improve updating extents and SRIDs

## v1.0.1

* Fixes
  * `ArcGIS.Portal.Item.update/3` updates more than only item categories, parallelizes updates

## v1.0.0

* BREAKING CHANGES (and how to migrate from earlier versions)
  * The `selector` option was removed from `Portal.post` and `Portal.get`. This was seldom used, and
    only made the code more complex and brittle. To migrate uses of `selector`, pattern match on the return value
    from `Portal.get` or `Portal.put` to get the same effect.
  * `form_data` passed to `ArcGIS.Feature.Service.post/4` and `ArcGIS.Portal.post/4` must now be a map.
    Previously, keyword lists were also accepted, but this was rarely used and only complicated the code base.
    To migrate, simply move from a keyword list to a map for any `form_data`.
  * Entries in `form_data` override duplicate entries in `options`. This prevents behaviour such as a default `1=1`
    where clause from overriding a where clause passed in as form data.
  * `ArcGIS.User.generate_token` accepts `%ArcGIS.Portal{}` as the first parameter, rather than the third.
    This matches the rest of the library where the portal struct is always the first parameter.
* Improvements
  * Added `ArcGIS.AsyncJob`, a utility module and structure for representing and interacting with asynchronous jobs on the platform.
  * Added `ArcGIS.Feature.MutationResult`, a utility module for processing the return values of mutations.
  * Added `ArcGIS.Feature.delete/4`, providing bulk delete with a where clause.
  * Increased API consistency (e.g. `%ArcGIS.Portal` is always the first parameter in a function)
  * Some ArcGIS errors have a description, but no message. In those cases, the description is now
    used as the message.
* Janitorial
  * Updated typespecs for accuracy

## v0.2.1

* Fixes
  * `ArcGIS.Portal.default_portal` returns an `%ArcGIS.Portal{}` struct in all cases, without `:ok` tuple wrapping.
    The typespec already noted this, but the function implementation di dnot follow that typing.

## v0.2.0

* Improvements
  * Add a `schema` field to `ArcGIS.Feature.Service`
  * Add `ArcGIS.Feature.Service.with_schema/1` to fetch and store a feature service schema
  * Support ArcGIS Enterprise
  * Add `order_by` to the list of supported query parameters
* Fixes
  * Fix service URL caching when the `verify_tls` is false
* Janitorial
  * More documentation and some improved typing

## v0.1.1

* Fixes
  * Always provide a referer and clientID when requesting a token

## v0.1.0

Initial release with support for:

* ArcGIS Portal
  * Both ArcGIS Online and Enterprise are supported
  * Service discovery via the `self` endpoint
  * HTTP GET and POST requests against a portal
  * Portal item queries
* Feature services
  * Create, update, and delete feature services
  * Create, update, delete, and query features
  * Fetch the schema of a feature service
