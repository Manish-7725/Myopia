"""Utility classes and functions for the API (Filters, Pagination, etc.)."""

from datetime import date

import django_filters
from django.contrib.auth import get_user_model
from django.db.models import Q
from django.utils.timezone import localdate
from rest_framework.exceptions import ValidationError as DRFValidationError
from rest_framework.pagination import PageNumberPagination

from backend.clinic.models import ClinicalVisit

User = get_user_model()

class StandardResultsSetPagination(PageNumberPagination):
    page_size = 50
    page_size_query_param = 'page_size'
    max_page_size = 1000

class UserFilter(django_filters.FilterSet):
    status = django_filters.CharFilter(method='filter_by_status')

    class Meta:
        model = User
        fields = ['status']

    def filter_by_status(self, queryset, name, value):
        if value == 'active':
            return queryset.filter(is_active=True)
        if value == 'pending':
            return queryset.filter(is_active=False, profile__email_verified=False)
        if value == 'blocked':
            return queryset.filter(is_active=False, profile__email_verified=True)
        if value == 'inactive':
            return queryset.filter(is_active=False)
        return queryset

def _parse_iso_date_param(raw_value: str, param_name: str) -> date:
    try:
        return date.fromisoformat(raw_value.strip())
    except ValueError:
        raise DRFValidationError({param_name: f"Invalid date format for '{param_name}'. Expected YYYY-MM-DD."})


def apply_common_filters(queryset, request, search_fields=None):
    """
    Helper to apply standard filters (search, date range, status) to a queryset.
    """
    # Search
    search_query = request.GET.get('q', '').strip() or request.GET.get('search', '').strip()
    if search_query and search_fields:
        q_objects = Q()
        for field in search_fields:
            q_objects |= Q(**{f"{field}__icontains": search_query})
        queryset = queryset.filter(q_objects)

    # Date Range
    from_date = request.GET.get('from_date')
    to_date = request.GET.get('to_date')
    
    # Determine date field based on model type (ClinicalVisit vs Student)
    model = queryset.model
    date_field = 'visit_date' if model == ClinicalVisit else 'created_at__date'

    if from_date:
        parsed_from = _parse_iso_date_param(from_date, 'from_date')
        queryset = queryset.filter(**{f"{date_field}__gte": parsed_from})
    if to_date:
        parsed_to = _parse_iso_date_param(to_date, 'to_date')
        queryset = queryset.filter(**{f"{date_field}__lte": parsed_to})

    # Status
    status = request.GET.get('status', '').strip()
    followup_status_terms = {'due', 'overdue', 'completed', 'scheduled', 'upcoming'}
    if status and status.lower() not in followup_status_terms:
        queryset = queryset.filter(status__iexact=status)
        
    return queryset


def apply_followup_status_filters(queryset, raw_status, *, date_field='visit_date'):
    """Apply follow-up specific status filters consistently across date and status."""
    status = (raw_status or '').strip().lower()
    if not status:
        return queryset

    today = localdate()

    if status in {'scheduled', 'due', 'upcoming'}:
        return queryset.filter(**{f'{date_field}__gte': today})
    if status == 'overdue':
        return queryset.filter(**{f'{date_field}__lt': today}).exclude(status__in=['submitted', 'validated', 'locked'])
    if status == 'completed':
        return queryset.filter(status__in=['submitted', 'validated', 'locked'])

    return queryset.filter(status__iexact=raw_status)
