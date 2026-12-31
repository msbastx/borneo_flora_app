from rest_framework.pagination import PageNumberPagination


class StandardPagination(PageNumberPagination):
    """Pagination untuk katalog spesies (cocok untuk infinite scroll di Flutter)."""

    page_size = 20
    page_size_query_param = "page_size"
    max_page_size = 100
